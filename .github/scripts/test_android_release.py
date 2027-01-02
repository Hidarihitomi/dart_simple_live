"""Offline release-swap fault injection. Never contacts GitHub or reads secrets.

Run: PYTHONDONTWRITEBYTECODE=1 python -m unittest discover \
     -s .github/scripts -p test_android_release.py -v
"""
import copy
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import urllib.parse

SPEC = importlib.util.spec_from_file_location('android_release', Path(__file__).with_name('android_release.py'))
r = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(r)


def sha(data):
    return 'sha256:' + hashlib.sha256(data).hexdigest()


def make_asset(asset_id, name, data):
    return {'id': asset_id, 'name': name, 'size': len(data), 'state': 'uploaded',
            'digest': sha(data), 'label': None, 'content_type': 'application/octet-stream',
            'created_at': '2027-01-02T06:00:00Z'}


class FakeGitHub:
    """Minimal REST state machine, including failures before/after a real write."""

    def __init__(self, normalize_rename_metadata=False):
        self.normalize_rename_metadata = normalize_rename_metadata
        self.release = {'id': 15, 'tag_name': '1.8.15', 'draft': False, 'prerelease': False,
                        'target_commitish': 'main', 'body': 'Original release notes',
                        'html_url': 'https://github.com/example/repo/releases/tag/1.8.15',
                        'upload_url': 'https://uploads.github.com/repos/example/repo/releases/15/assets{?name,label}'}
        self.assets = {1: make_asset(1, r.APK_NAME, b'old apk'),
                       2: make_asset(2, 'SHA256SUMS', b'old sums'),
                       3: make_asset(3, 'unrelated.txt', b'keep me')}
        self.next_id = 100
        self.events = []
        self.history = []
        self.rules = []
        self.network_down = False

    def state(self):
        return copy.deepcopy(dict(self.release, assets=list(self.assets.values())))

    def once(self, predicate, mode='before', action=None):
        self.rules.append([predicate, mode, action])

    def api(self, method, path, data=None, binary=False):
        if self.network_down:
            raise TimeoutError('GET reconciliation is unavailable')
        parsed = urllib.parse.urlparse(path)
        route = parsed.path
        event = (method, path, copy.deepcopy(data))
        self.events.append(event)
        rule = next((rule for rule in self.rules if rule[0](method, path, data)), None)
        if rule:
            self.rules.remove(rule)
            if rule[1] in ('before', 'inject'):
                if rule[2]:
                    rule[2](self)
                if rule[1] == 'before':
                    raise TimeoutError('simulated before-write failure')
        response = self._apply(method, route, parsed.query, data)
        if method != 'GET':
            self.history.append((event, self.state()))
        if rule and rule[1] == 'after':
            if rule[2]:
                rule[2](self)
            raise TimeoutError('simulated response lost after write')
        if rule and rule[1] == 'malformed':
            return {'unexpected': True}
        return copy.deepcopy(response)

    def _apply(self, method, route, query, data):
        if method == 'GET':
            if route.endswith('/tags/1.8.15') or route == '/repos/example/repo/releases/15':
                return self.state()
            if route == '/repos/example/repo/releases/15/assets':
                params = urllib.parse.parse_qs(query)
                page, size = int(params['page'][0]), int(params['per_page'][0])
                return list(self.assets.values())[(page - 1) * size:page * size]
        if method == 'POST':
            name = urllib.parse.parse_qs(query)['name'][0]
            if any(a['name'] == name for a in self.assets.values()):
                raise RuntimeError('422 duplicate asset name')
            asset = make_asset(self.next_id, name, data)
            self.assets[self.next_id] = asset
            self.next_id += 1
            return asset
        if method == 'PATCH' and route == '/repos/example/repo/releases/15':
            self.release.update(data)
            return self.state()
        if '/releases/assets/' in route:
            asset_id = int(route.rsplit('/', 1)[1])
            if asset_id not in self.assets:
                raise RuntimeError('404')
            if method == 'PATCH':
                if any(a['name'] == data['name'] and a['id'] != asset_id for a in self.assets.values()):
                    raise RuntimeError('422 duplicate asset name')
                self.assets[asset_id].update(data)
                if self.normalize_rename_metadata:
                    # GitHub infers MIME from the new extension and normalizes null labels.
                    self.assets[asset_id].update(
                        content_type=('application/vnd.android.package-archive'
                                      if data['name'].endswith('.apk') else 'application/octet-stream'),
                        label=self.assets[asset_id]['label'] or '')
                return self.assets[asset_id]
            if method == 'DELETE':
                del self.assets[asset_id]
                return None
        raise AssertionError('Unexpected API call: ' + method + ' ' + route)


def write(method):
    return lambda m, p, d: m == method


def rename(asset_id=None, name=None):
    return lambda m, p, d: (m == 'PATCH' and '/releases/assets/' in p
                           and (asset_id is None or p.endswith('/' + str(asset_id)))
                           and (name is None or d.get('name') == name))


def body_patch(m, p, d):
    return m == 'PATCH' and p.endswith('/releases/15') and 'body' in d


class PublicationTests(unittest.TestCase):
    def setUp(self):
        self.server = FakeGitHub()
        self.before = self.server.state()
        self.payloads = {r.APK_NAME: b'new validated apk', 'SHA256SUMS': b'new sums'}
        self.token = '321-2-a1b2c3d4e5f6'
        self.env = patch.dict(os.environ, {'GITHUB_REPOSITORY': 'example/repo', 'RELEASE_TAG': '1.8.15'}, clear=True)
        self.env.start()
        self.mock = patch.object(r, 'api', self.server.api)
        self.mock.start()
        self.no_network = patch.object(r.urllib.request, 'urlopen', side_effect=AssertionError('Network forbidden'))
        self.no_network.start()
        self.addCleanup(self.env.stop)
        self.addCleanup(self.mock.stop)
        self.addCleanup(self.no_network.stop)

    def transaction(self):
        return r.ReleaseTransaction(copy.deepcopy(self.before), self.payloads, 'New build notes', self.token)

    def originals(self):
        indexed = {a['name']: a for a in self.server.assets.values()}
        for name in r.NAMES:
            old = next(a for a in self.before['assets'] if a['name'] == name)
            self.assertEqual(indexed[name], old)
        self.assertIn(3, self.server.assets)

    def only_originals(self):
        self.originals()
        self.assertEqual(set(self.server.assets), {1, 2, 3})
        self.assertEqual(self.server.release['body'], 'Original release notes')

    def failed(self, tx=None, includes=None):
        with self.assertRaises(r.PublishError) as result:
            (tx or self.transaction()).execute()
        if includes:
            self.assertIn(includes, str(result.exception))
        return str(result.exception)

    def succeeded(self, tx=None):
        result = (tx or self.transaction()).execute()
        indexed = {a['name']: a for a in result['assets']}
        for name in r.NAMES:
            self.assertEqual(indexed[name]['digest'], sha(self.payloads[name]))
            self.assertGreaterEqual(indexed[name]['id'], 100)
        self.assertEqual(result['body'], 'New build notes')
        self.assertEqual(set(indexed), {*r.NAMES, 'unrelated.txt'})
        return result

    def test_success_order_and_no_early_delete(self):
        self.succeeded()
        writes = [(event, state) for event, state in self.server.history]
        self.assertEqual([e[0] for e, _ in writes], ['POST', 'POST', 'PATCH', 'PATCH',
                                                 'PATCH', 'PATCH', 'PATCH', 'DELETE', 'DELETE'])
        first_delete = next(i for i, (e, _) in enumerate(writes) if e[0] == 'DELETE')
        for _, state in writes[:first_delete]:
            self.assertTrue({1, 2}.issubset({a['id'] for a in state['assets']}))
        self.assertTrue(all('.pending-' + self.token in urllib.parse.unquote(e[1])
                            for e, _ in writes if e[0] == 'POST'))
        # Every single write, regardless of its returned body, is followed by GET.
        for i, event in enumerate(self.server.events):
            if event[0] != 'GET':
                self.assertEqual(self.server.events[i + 1][0], 'GET')
        body_index = next(i for i, event in enumerate(self.server.events) if body_patch(*event))
        self.assertEqual(self.server.events[body_index - 1][0], 'GET')

    def test_rename_mime_and_label_normalization_succeeds(self):
        self.server.normalize_rename_metadata = True
        result = self.succeeded()
        apk = next(a for a in result['assets'] if a['name'] == r.APK_NAME)
        self.assertEqual(apk['content_type'], 'application/vnd.android.package-archive')
        self.assertEqual(apk['label'], '')

    def test_rollback_tolerates_rename_mime_and_label_normalization(self):
        self.server.normalize_rename_metadata = True
        self.server.once(body_patch)
        error = self.failed(includes='Both original IDs')
        self.assertIn('body update not confirmed', error)
        self.assertEqual(set(self.server.assets), {1, 2, 3})
        self.assertEqual(self.server.release['body'], self.before['body'])
        for old in self.before['assets'][:2]:
            restored = self.server.assets[old['id']]
            self.assertEqual(restored['name'], old['name'])
            self.assertEqual(r.asset_signature(restored), r.asset_signature(old))
            self.assertEqual(restored['label'], '')
        self.assertEqual(self.server.assets[1]['content_type'],
                         'application/vnd.android.package-archive')

    def test_first_upload_rejected(self):
        self.server.once(write('POST'))
        self.failed(includes='Upload missing')
        self.only_originals()
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_second_upload_rejected_cleans_only_known_pending(self):
        self.server.once(lambda m, p, d: m == 'POST' and 'SHA256SUMS.pending' in p)
        self.failed(includes='Both original IDs')
        self.only_originals()
        deletions = [e[1] for e in self.server.events if e[0] == 'DELETE']
        self.assertEqual(deletions, ['/repos/example/repo/releases/assets/100'])

    def test_upload_timeout_after_server_commit_is_reconciled(self):
        self.server.once(write('POST'), 'after')
        self.succeeded()
        self.assertEqual(sum(e[0] == 'POST' for e in self.server.events), 2)

    def test_malformed_upload_response_is_reconciled_from_get(self):
        self.server.once(write('POST'), 'malformed')
        self.succeeded()

    def test_upload_wrong_server_digest_preserves_unverified_pending(self):
        self.server.once(write('POST'), 'after',
                         lambda s: s.assets[100].update(digest='sha256:' + '0' * 64))
        error = self.failed(includes='digest mismatch')
        self.originals()
        self.assertIn(100, self.server.assets)
        self.assertIn('.pending-' + self.token, error)
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_upload_incomplete_starter_is_not_deleted(self):
        self.server.once(write('POST'), 'after',
                         lambda s: s.assets[100].update(state='starter', size=0, digest=None))
        self.failed(includes='retained')
        self.originals()
        self.assertEqual(self.server.assets[100]['state'], 'starter')

    def test_unknown_upload_with_failed_get_preserves_all(self):
        self.server.once(write('POST'), 'after', lambda s: setattr(s, 'network_down', True))
        error = self.failed(includes='write outcome unknown')
        self.assertIn('Current server state unavailable', error)
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100})
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_old_backup_rename_failures_restore_both(self):
        for asset_id in (1, 2):
            with self.subTest(asset_id=asset_id):
                self.server = FakeGitHub()
                r.api = self.server.api
                self.server.once(rename(asset_id))
                self.failed(includes='Both original IDs')
                self.only_originals()

    def test_old_backup_rename_timeouts_after_commit_are_reconciled(self):
        for asset_id in (1, 2):
            with self.subTest(asset_id=asset_id):
                self.server = FakeGitHub()
                r.api = self.server.api
                self.server.once(rename(asset_id), 'after')
                self.succeeded()

    def test_promotion_failures_restore_pair(self):
        for name in r.NAMES:
            with self.subTest(name=name):
                self.server = FakeGitHub()
                r.api = self.server.api
                self.server.once(rename(name=name))
                self.failed(includes='Both original IDs')
                self.only_originals()
                # Rollback removes no original asset, even after one new promotion.
                self.assertTrue(all(not e[1].endswith(('/1', '/2'))
                                    for e in self.server.events if e[0] == 'DELETE'))

    def test_promotion_timeouts_after_commit_are_reconciled(self):
        for name in r.NAMES:
            with self.subTest(name=name):
                self.server = FakeGitHub()
                r.api = self.server.api
                self.server.once(rename(name=name), 'after')
                self.succeeded()

    def test_body_failure_restores_pair_and_old_notes(self):
        self.server.once(body_patch)
        self.failed(includes='body update not confirmed')
        self.only_originals()

    def test_body_timeout_after_commit_reconciles_and_succeeds(self):
        self.server.once(body_patch, 'after')
        self.succeeded()

    def test_first_cleanup_failure_can_still_rollback(self):
        self.server.once(lambda m, p, d: m == 'DELETE' and p.endswith('/1'))
        self.failed(includes='Both original IDs')
        self.only_originals()

    def test_second_cleanup_failure_preserves_remaining_backups_and_new_pair(self):
        self.server.once(lambda m, p, d: m == 'DELETE' and p.endswith('/2'))
        error = self.failed(includes='Automatic rollback incomplete')
        self.assertIn('full rollback is impossible', error)
        self.assertNotIn(1, self.server.assets)
        self.assertTrue({2, 3, 100, 101}.issubset(self.server.assets))
        self.assertIn('.backup-' + self.token, self.server.assets[2]['name'])
        self.assertEqual(self.server.assets[100]['name'], r.APK_NAME)
        self.assertEqual(self.server.assets[101]['name'], 'SHA256SUMS')
        self.assertEqual(self.server.release['body'], 'New build notes')
        deletions = [e[1] for e in self.server.events if e[0] == 'DELETE']
        self.assertEqual(deletions, ['/repos/example/repo/releases/assets/1',
                                     '/repos/example/repo/releases/assets/2'])

    def test_cleanup_timeouts_after_commit_are_reconciled(self):
        for asset_id in (1, 2):
            with self.subTest(asset_id=asset_id):
                self.server = FakeGitHub()
                r.api = self.server.api
                self.server.once(lambda m, p, d: m == 'DELETE' and p.endswith('/' + str(asset_id)), 'after')
                self.succeeded()

    def test_rollback_cleanup_failure_keeps_restored_originals(self):
        self.server.once(body_patch)
        self.server.once(lambda m, p, d: m == 'DELETE' and p.endswith('/100'))
        error = self.failed(includes='pending cleanup not confirmed')
        self.originals()
        self.assertTrue({1, 2, 3, 100, 101}.issubset(self.server.assets))
        self.assertIn('.pending-' + self.token, error)

    def test_rollback_rename_timeout_is_reconciled(self):
        self.server.once(body_patch)
        # Renaming an original back to its formal name happens only during rollback.
        self.server.once(rename(1, r.APK_NAME), 'after')
        self.failed(includes='Both original IDs')
        self.only_originals()

    def test_rollback_rename_failure_preserves_all_payloads(self):
        self.server.once(body_patch)
        self.server.once(rename(1, r.APK_NAME))
        self.failed(includes='Automatic rollback incomplete')
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101})
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_preflight_rejects_old_id_digest_name_size_or_state_change_without_write(self):
        mutations = [lambda s: s.assets[1].update(digest='sha256:' + '1' * 64),
                     lambda s: s.assets[1].update(name='externally-renamed.apk'),
                     lambda s: s.assets[1].update(size=1),
                     lambda s: s.assets[1].update(state='starter'),
                     lambda s: s.assets[1].update(id=777),
                     lambda s: s.release.update(body='External notes'),
                     lambda s: s.release.update(tag_name='new-tag')]
        for mutate in mutations:
            with self.subTest(mutate=mutate):
                self.server = FakeGitHub()
                r.api = self.server.api
                mutate(self.server)
                self.failed()
                self.assertFalse(any(e[0] != 'GET' for e in self.server.events))

    def test_preflight_missing_digest_fails_closed_without_write(self):
        self.before['assets'][0]['digest'] = None
        self.failed(includes='Missing server SHA-256')
        self.assertFalse(any(e[0] != 'GET' for e in self.server.events))

    def test_external_formal_name_conflict_preserves_every_asset(self):
        tx = self.transaction()
        def conflict(s):
            s.assets[700] = make_asset(700, r.APK_NAME, b'external publication')
        self.server.once(rename(2, tx.backup['SHA256SUMS']), 'after', conflict)
        error = self.failed(tx, includes='External asset occupies formal name')
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101, 700})
        self.assertEqual(self.server.assets[700]['name'], r.APK_NAME)
        self.assertIn('ALL remaining recovery assets', error)
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_external_body_conflict_restores_originals_but_does_not_overwrite_notes(self):
        self.server.once(rename(101, 'SHA256SUMS'), 'after',
                         lambda s: s.release.update(body='Concurrent editor notes'))
        error = self.failed(includes='External release body preserved')
        self.originals()
        self.assertEqual(set(self.server.assets), {1, 2, 3})
        self.assertEqual(self.server.release['body'], 'Concurrent editor notes')
        self.assertIn('body changed concurrently', error)

    def test_external_modified_backup_is_preserved_without_partial_rollback(self):
        self.server.once(body_patch, 'after',
                         lambda s: s.assets[1].update(digest='sha256:' + 'f' * 64))
        self.failed(includes='Cannot restore BOTH originals')
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101})
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_unrelated_pending_is_never_deleted(self):
        self.server.assets[50] = make_asset(50, r.APK_NAME + '.pending-another-run', b'unrelated')
        self.server.once(body_patch)
        self.failed()
        self.originals()
        self.assertEqual(set(self.server.assets), {1, 2, 3, 50})

    def test_same_token_collision_is_not_deleted(self):
        tx = self.transaction()
        self.server.assets[50] = make_asset(50, tx.pending[r.APK_NAME], b'not ours')
        self.failed(tx, includes='Transaction name collision')
        self.assertIn(50, self.server.assets)
        self.assertFalse(any(e[0] != 'GET' for e in self.server.events))

    def test_assets_are_paginated_not_taken_from_truncated_embedded_list(self):
        for i in range(4, 205):
            self.server.assets[i + 1000] = make_asset(i + 1000, 'extra-' + str(i), b'extra')
        found = r.read_release_assets(dict(self.server.release, assets=[]))
        self.assertEqual(len(found['assets']), 204)
        self.assertEqual(sum('/assets?' in e[1] for e in self.server.events), 3)

    def test_duplicate_names_fail_closed(self):
        self.server.assets[500] = make_asset(500, r.APK_NAME, b'conflict')
        self.failed(includes='Duplicate asset')
        self.assertFalse(any(e[0] != 'GET' for e in self.server.events))

    def test_malformed_rename_body_and_delete_responses_are_reconciled(self):
        for predicate in (rename(1), body_patch, write('DELETE')):
            with self.subTest(predicate=predicate):
                self.server = FakeGitHub()
                r.api = self.server.api
                self.server.once(predicate, 'malformed')
                self.succeeded()

    def test_unknown_rename_outcome_preserves_all_assets(self):
        self.server.once(rename(1), 'after', lambda s: setattr(s, 'network_down', True))
        error = self.failed(includes='write outcome unknown')
        self.assertIn('ALL remaining recovery assets', error)
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101})
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_unknown_body_outcome_preserves_pair_and_both_backups(self):
        self.server.once(body_patch, 'after', lambda s: setattr(s, 'network_down', True))
        self.failed(includes='write outcome unknown')
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101})
        self.assertEqual(self.server.assets[100]['name'], r.APK_NAME)
        self.assertEqual(self.server.assets[101]['name'], 'SHA256SUMS')
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_final_new_digest_conflict_prevents_body_update_and_cleanup(self):
        self.server.once(rename(101, 'SHA256SUMS'), 'after',
                         lambda s: s.assets[100].update(digest='sha256:' + 'f' * 64))
        self.failed(includes='Replacement changed externally')
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101})
        self.assertFalse(any(body_patch(*e) or e[0] == 'DELETE' for e in self.server.events))

    def test_old_digest_change_during_staging_prevents_backup_rename(self):
        self.server.once(write('POST'), 'after',
                         lambda s: s.assets[1].update(digest='sha256:' + 'e' * 64))
        self.failed(includes='Asset identity/digest/metadata changed')
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100})
        self.assertFalse(any(e[0] in ('PATCH', 'DELETE') for e in self.server.events))

    def test_external_pending_collision_during_rollback_is_preserved(self):
        tx = self.transaction()
        self.server.once(body_patch, 'before', lambda s: s.assets.update({
            700: make_asset(700, tx.pending[r.APK_NAME], b'foreign pending')}))
        self.failed(tx, includes='Both original IDs')
        self.originals()
        self.assertEqual(set(self.server.assets), {1, 2, 3, 700})
        self.assertEqual(self.server.assets[700]['name'], tx.pending[r.APK_NAME])

    def test_rollback_body_failure_leaves_original_names_and_all_pending_assets(self):
        # The new body is confirmed, then a subsequent operation fails. Fail
        # the rollback's attempt to restore the original notes as well.
        tx = self.transaction()
        real_update = tx.update_body
        def fail_after_body():
            real_update()
            raise RuntimeError('simulated failure after body update')
        with patch.object(tx, 'update_body', side_effect=fail_after_body):
            self.server.once(lambda m, p, d: body_patch(m, p, d)
                             and d['body'] == 'Original release notes')
            self.failed(tx, includes='Original body restoration not confirmed')
        self.originals()
        self.assertEqual(set(self.server.assets), {1, 2, 3, 100, 101})
        self.assertFalse(any(e[0] == 'DELETE' for e in self.server.events))

    def test_preflight_saves_old_identity_digest_and_name(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, {
                'RUNNER_TEMP': directory, 'GITHUB_SHA': 'a' * 40}):
            r.preflight()
            saved = json.loads((Path(directory) / 'slive-release-before.json').read_text())
        self.assertEqual(saved, self.before)
        for asset in saved['assets'][:2]:
            self.assertIn('id', asset)
            self.assertIn('digest', asset)
            self.assertIn('name', asset)
            self.assertIn('size', asset)

    def test_release_notes_distinguish_apk_commit_checksum_from_old_tag_archives(self):
        body = r.publication_body(self.before, {'commit': 'a' * 40, 'sha256': 'b' * 64,
                                               'run_url': 'https://github.com/example/repo/actions/runs/321'})
        self.assertIn('Source code (zip) / Source code (tar.gz)', body)
        self.assertIn('原 1.8.15 标签', body)
        self.assertIn('不是本次 APK 新提交的源码快照', body)
        self.assertIn('仅用于校验上述 APK 二进制', body)

    def test_publish_wrapper_uses_run_attempt_random_suffix_and_validates_metadata(self):
        # Caller supplies TMPDIR outside the repo; the test itself creates no repo artifacts.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            out = root / 'out'
            out.mkdir()
            payload = b'real wrapper apk'
            digest = hashlib.sha256(payload).hexdigest()
            (out / r.APK_NAME).write_bytes(payload)
            (out / 'SHA256SUMS').write_text(digest + '  ' + r.APK_NAME + '\n')
            (out / 'build-metadata.json').write_text(json.dumps({'apk': r.APK_NAME,
                'sha256': digest, 'commit': 'c' * 40, 'run_url': 'https://example.invalid/run/321'}))
            (root / 'slive-release-before.json').write_text(json.dumps(self.before))
            with patch.dict(os.environ, {'RUNNER_TEMP': directory, 'GITHUB_RUN_ID': '321',
                     'GITHUB_RUN_ATTEMPT': '2', 'GITHUB_SHA': 'c' * 40,
                     'GITHUB_STEP_SUMMARY': str(root / 'summary.md')}), \
                    patch.object(r, 'OUT', out), patch.object(r.secrets, 'token_hex', return_value='abc123'):
                r.publish()
            posts = [urllib.parse.unquote(e[1]) for e in self.server.events if e[0] == 'POST']
            self.assertTrue(all('.pending-321-2-abc123' in path for path in posts))
            self.assertIn(digest, (root / 'summary.md').read_text())


if __name__ == '__main__':
    unittest.main()
