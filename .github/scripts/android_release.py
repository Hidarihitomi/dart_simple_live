"""Build/release checks for the manually dispatched Android ARM64 workflow."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'release-out'
APK_NAME = 'Slive-1.8.15-arm64-v8a.apk'
API = 'https://api.github.com'


def api(method, path, data=None, binary=False):
    url = path if path.startswith('https://') else API + path
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != 'https' or parsed.hostname not in {'api.github.com', 'uploads.github.com'}:
        raise ValueError('Refusing a non-GitHub API endpoint')
    headers = {
        'Authorization': 'Bearer ' + os.environ['GH_TOKEN'],
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'Slive-Android-release',
        'X-GitHub-Api-Version': '2022-11-28',
    }
    if binary:
        payload = data
        headers['Content-Type'] = 'application/octet-stream'
    else:
        payload = None if data is None else json.dumps(data).encode()
        headers['Content-Type'] = 'application/json'
    request = urllib.request.Request(url, data=payload, method=method, headers=headers)
    with urllib.request.urlopen(request, timeout=180) as response:
        raw = response.read()
        return json.loads(raw) if raw else None


def release_path():
    repository = os.environ['GITHUB_REPOSITORY']
    if not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', repository):
        raise ValueError('Invalid GitHub repository')
    return '/repos/' + repository + '/releases'


NAMES = (APK_NAME, 'SHA256SUMS')


class PublishError(RuntimeError):
    """A publication did not finish; the message describes retained recovery assets."""


def require(condition, message):
    # Publishing checks must not disappear when Python is invoked with -O.
    if not condition:
        raise PublishError(message)


def asset_index(release):
    assets = release['assets']
    require(isinstance(assets, list), 'Invalid server asset list')
    ids = [a['id'] for a in assets]
    names = [a['name'] for a in assets]
    require(len(ids) == len(set(ids)) and len(names) == len(set(names)),
            'Duplicate asset IDs/names; refusing ambiguous publication')
    return {a['name']: a for a in assets}


def asset_signature(asset):
    """Immutable payload/identity, excluding the name changed by this transaction."""
    require(isinstance(asset.get('id'), int) and not isinstance(asset['id'], bool)
            and asset['id'] > 0, 'Missing/invalid asset ID')
    require(isinstance(asset.get('digest'), str)
            and re.fullmatch(r'sha256:[0-9a-f]{64}', asset['digest']),
            'Missing server SHA-256 digest; refusing an unverifiable replacement')
    require(isinstance(asset.get('size'), int) and asset['size'] >= 0
            and asset.get('state') == 'uploaded', 'Asset is not completely uploaded')
    # Renames can make GitHub re-infer content_type and normalize label None to ''.
    # Pin only payload identity; neither presentation field is immutable.
    return {key: asset.get(key) for key in
            ('id', 'digest', 'size', 'state', 'created_at')}


def release_signature(release):
    # updated_at changes for our own operations; body is guarded separately.
    return {key: release.get(key) for key in
            ('id', 'tag_name', 'target_commitish', 'draft', 'prerelease', 'upload_url')}


def release_body(release):
    return release.get('body') or ''


def read_release_assets(release):
    """Do not rely on a possibly truncated embedded release.assets collection."""
    assets = []
    for page in range(1, 1001):
        batch = api('GET', release_path() + '/' + str(release['id'])
                    + '/assets?per_page=100&page=' + str(page))
        require(isinstance(batch, list), 'Invalid paginated asset response')
        assets.extend(batch)
        if len(batch) < 100:
            result = dict(release, assets=assets)
            asset_index(result)
            return result
    raise PublishError('Asset pagination limit reached; refusing incomplete state')


def existing_release():
    tag = os.environ['RELEASE_TAG']
    require(tag == '1.8.15', 'This workflow replaces the existing 1.8.15 ARM64 assets only')
    release = api('GET', release_path() + '/tags/' + urllib.parse.quote(tag, safe=''))
    require(not release['draft'] and release['tag_name'] == tag, 'Release/tag changed')
    release = read_release_assets(release)
    assets = asset_index(release)
    require(all(name in assets for name in NAMES), 'Existing assets must be present')
    for name in NAMES:
        asset_signature(assets[name])
    return release


def preflight():
    release = existing_release()
    path = Path(os.environ['RUNNER_TEMP']) / 'slive-release-before.json'
    path.write_text(json.dumps(release, indent=2))
    print('Existing release:', release['html_url'])
    print('Build source:', os.environ['GITHUB_SHA'])


def signing():
    required = ['KEYSTORE_BASE64', 'STORE_PASSWORD', 'KEY_PASSWORD', 'KEY_ALIAS']
    assert all(os.environ.get(name) for name in required), 'Release signing secrets are required'
    key = Path(os.environ['RUNNER_TEMP']) / 'slive-release.p12'
    key.write_bytes(base64.b64decode(''.join(os.environ['KEYSTORE_BASE64'].split()), validate=True))
    key.chmod(0o600)

    def property_value(value):
        result = ''
        for char in value:
            if char == '\n':
                result += r'\n'
            elif char == '\r':
                result += r'\r'
            elif char in '\\:=#! ':
                result += '\\' + char
            else:
                result += char
        return result

    properties = {
        'storeFile': str(key),
        'storePassword': os.environ['STORE_PASSWORD'],
        'keyPassword': os.environ['KEY_PASSWORD'],
        'keyAlias': os.environ['KEY_ALIAS'],
    }
    path = ROOT / 'simple_live_app/android/key.properties'
    path.write_text(''.join(k + '=' + property_value(v) + '\n' for k, v in properties.items()))
    path.chmod(0o600)
    print('Release signing configured; credentials are not logged')


def verify():
    source = ROOT / 'simple_live_app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk'
    assert source.is_file() and source.stat().st_size > 10_000_000
    build_tools = Path(os.environ['ANDROID_HOME']) / 'build-tools/36.0.0'

    def tool(name, *args):
        return subprocess.check_output([str(build_tools / name), *map(str, args)], text=True)

    signature = tool('apksigner', 'verify', '--verbose', '--print-certs', source)
    certificate = re.search(r'Signer #1 certificate SHA-256 digest: (\w+)', signature).group(1)
    assert certificate == os.environ['EXPECTED_SIGNER_SHA256'], 'Unexpected release signer'
    assert 'Verified using v2 scheme (APK Signature Scheme v2): true' in signature
    assert 'Verified using v3 scheme (APK Signature Scheme v3): true' in signature
    tool('zipalign', '-c', '-P', '16', '4', source)
    badging = tool('aapt', 'dump', 'badging', source)
    assert "name='com.slotsun.slive' versionCode='10815' versionName='1.8.15'" in badging
    assert "native-code: 'arm64-v8a'" in badging
    assert "targetSdkVersion:'37'" in badging
    manifest = tool('aapt', 'dump', 'xmltree', source, 'AndroidManifest.xml')
    for value in ['com.slotsun.slive.MainActivity', 'com.slotsun.slive.PlaybackService',
                  'com.slotsun.slive.PlaybackService$PauseReceiver', 'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK']:
        assert value in manifest, value
    with ZipFile(source) as archive:
        assert archive.testzip() is None
        names = archive.namelist()
        assert len(names) == len(set(names))
        abis = {n.split('/')[1] for n in names if n.startswith('lib/') and n.endswith('.so')}
        assert abis == {'arm64-v8a'}, abis
        for library in ['libapp.so', 'libflutter.so', 'libmpv.so', 'libmediakitandroidhelper.so', 'librust_lib_simple_live_app.so']:
            assert 'lib/arm64-v8a/' + library in names, library
        dexes = [archive.read(n) for n in names if re.fullmatch(r'classes[0-9]*\.dex', n)]
        for value in [b'Lcom/slotsun/slive/MainActivity;', b'Lcom/slotsun/slive/PlaybackService;',
                      b'Lcom/slotsun/slive/PlaybackService$PauseReceiver;', b'slive/playback', b'slive/login']:
            assert any(value in dex for dex in dexes), value
        assert archive.getinfo('assets/flutter_assets/AssetManifest.bin').file_size > 0
    OUT.mkdir(exist_ok=True)
    shutil.copyfile(source, OUT / APK_NAME)
    digest = hashlib.sha256((OUT / APK_NAME).read_bytes()).hexdigest()
    (OUT / 'SHA256SUMS').write_text(digest + '  ' + APK_NAME + '\n')
    metadata = {'commit': os.environ['GITHUB_SHA'], 'run_url': os.environ['GITHUB_SERVER_URL'] + '/' + os.environ['GITHUB_REPOSITORY'] + '/actions/runs/' + os.environ['GITHUB_RUN_ID'], 'apk': APK_NAME, 'sha256': digest, 'bytes': source.stat().st_size, 'signer_sha256': certificate}
    (OUT / 'build-metadata.json').write_text(json.dumps(metadata, indent=2) + '\n')
    print(json.dumps(metadata, indent=2))


class ReleaseTransaction:
    """Recoverable two-asset swap; GitHub offers no atomic multi-asset/CAS API.

    Every write (even a timeout or a malformed response) is followed by GETs.
    Never retry a write blindly. Old payloads survive until final IDs, names,
    server digests AND release body have all been read back successfully.
    """

    def __init__(self, before, payloads, body, token):
        self.before = before
        self.payloads = payloads
        self.desired_body = body
        self.expected_body = release_body(before)
        self.token = token
        self.base = release_path() + '/' + str(before['id'])
        indexed = asset_index(before)
        require(all(name in indexed for name in NAMES), 'Incomplete preflight snapshot')
        self.old = {name: dict(indexed[name]) for name in NAMES}
        for asset in self.old.values():
            asset_signature(asset)
        self.new = {}
        self.pending = {name: name + '.pending-' + token for name in NAMES}
        self.backup = {name: name + '.backup-' + token for name in NAMES}
        self.positions = {a['id']: a['name'] for a in self.old.values()}
        self.recovery_names = {}
        self.deleted_old = set()

    def snapshot(self):
        release = api('GET', self.base)
        require(release['id'] == self.before['id'], 'Unexpected release ID')
        return read_release_assets(release)

    def guard(self, release):
        require(release_signature(release) == release_signature(self.before),
                'Release metadata changed since preflight; possible concurrent publisher')
        require(release_body(release) == self.expected_body,
                'Release body changed concurrently')
        indexed = {a['id']: a for a in asset_index(release).values()}
        for asset in (*self.old.values(), *self.new.values()):
            asset_id = asset['id']
            if asset_id in self.deleted_old:
                require(asset_id not in indexed, 'Deleted backup unexpectedly reappeared')
                continue
            current = indexed.get(asset_id)
            require(current is not None, 'Tracked asset disappeared: ' + str(asset_id))
            require(asset_signature(current) == asset_signature(asset),
                    'Asset identity/digest/metadata changed: ' + str(asset_id))
            require(current['name'] == self.positions[asset_id],
                    'Asset name changed concurrently: ' + str(asset_id))
        return release

    def state(self):
        return self.guard(self.snapshot())

    def write_and_read(self, method, path, data=None, binary=False):
        error = ''
        try:
            # Response bodies are not proof of completion; GET is authoritative.
            api(method, path, data, binary=binary)
        except Exception as exc:
            error = ' (' + type(exc).__name__ + ': ' + str(exc) + ')'
        try:
            return self.snapshot(), error
        except Exception as exc:
            raise PublishError('Cannot reconcile ' + method + ' using GET; '
                               'write outcome unknown' + error) from exc

    def upload(self, name):
        pending = self.pending[name]
        require(pending not in asset_index(self.state()), 'Pending name already occupied: ' + pending)
        data = self.payloads[name]
        upload_base = self.before['upload_url'].split('{', 1)[0]
        after, error = self.write_and_read('POST', upload_base + '?'
                                          + urllib.parse.urlencode({'name': pending}),
                                          data, binary=True)
        asset = asset_index(after).get(pending)
        require(asset is not None and asset.get('state') == 'uploaded'
                and asset.get('size') == len(data)
                and asset.get('digest') == 'sha256:' + hashlib.sha256(data).hexdigest(),
                'Upload missing/incomplete or server digest mismatch: ' + pending + error
                + '; any unverified asset is retained, not guessed to be ours')
        asset_signature(asset)
        require(asset['id'] not in {a['id'] for a in self.before['assets']}
                and asset['id'] not in self.positions, 'Upload reused an existing asset ID')
        self.new[name] = dict(asset)
        self.positions[asset['id']] = pending
        self.guard(after)

    def rename(self, asset, destination):
        current = self.state()
        require(destination not in asset_index(current), 'Destination occupied: ' + destination)
        asset_id = asset['id']
        after, error = self.write_and_read('PATCH', release_path() + '/assets/' + str(asset_id),
                                          {'name': destination})
        observed = {a['id']: a for a in asset_index(after).values()}.get(asset_id)
        require(observed is not None and observed['name'] == destination,
                'Rename not confirmed for ID ' + str(asset_id) + ' to ' + destination + error)
        self.positions[asset_id] = destination
        self.guard(after)

    def verify_formal(self, release):
        self.guard(release)
        indexed = asset_index(release)
        for name in NAMES:
            require(name in self.new and name in indexed
                    and indexed[name]['id'] == self.new[name]['id']
                    and indexed[name]['digest'] == 'sha256:'
                    + hashlib.sha256(self.payloads[name]).hexdigest(),
                    'Final name/ID/server digest verification failed: ' + name)
        return release

    def update_body(self):
        self.verify_formal(self.state())  # separate final GET before changing notes
        after, error = self.write_and_read('PATCH', self.base, {'body': self.desired_body})
        require(release_body(after) == self.desired_body,
                'Release body update not confirmed' + error)
        self.expected_body = self.desired_body
        self.verify_formal(after)
        self.verify_formal(self.state())  # a fresh GET is the cleanup barrier

    def delete_backup(self, name):
        self.verify_formal(self.state())
        asset_id = self.old[name]['id']
        require(self.positions[asset_id] == self.backup[name], 'Not our backup name')
        after, error = self.write_and_read('DELETE', release_path() + '/assets/' + str(asset_id))
        require(asset_id not in {a['id'] for a in after['assets']},
                'Backup cleanup not confirmed for ID ' + str(asset_id) + error)
        self.deleted_old.add(asset_id)
        self.verify_formal(after)

    def recoverable(self, release):
        """Check the *whole* rollback before touching either formal asset name."""
        require(release_signature(release) == release_signature(self.before),
                'Release metadata changed; automatic rollback is unsafe')
        indexed = asset_index(release)
        by_id = {a['id']: a for a in indexed.values()}
        own_new_ids = {a['id'] for a in self.new.values()}
        for name, old in self.old.items():
            asset = by_id.get(old['id'])
            require(asset is not None and asset_signature(asset) == asset_signature(old)
                    and asset['name'] in (name, self.backup[name]),
                    'Cannot restore BOTH originals: old ID ' + str(old['id'])
                    + ' is missing/changed/externally renamed')
            formal = indexed.get(name)
            require(formal is None or formal['id'] == old['id'] or formal['id'] in own_new_ids,
                    'External asset occupies formal name: ' + name)
        for name, new in self.new.items():
            asset = by_id.get(new['id'])
            if asset is None:
                continue
            allowed = {name, self.pending[name], self.recovery_names.get(new['id'])}
            require(asset_signature(asset) == asset_signature(new) and asset['name'] in allowed,
                    'Replacement changed externally; preserve all recovery assets')
        return indexed, by_id

    def recovery_rename(self, asset_id, source, destination):
        current = self.snapshot()
        indexed, by_id = self.recoverable(current)
        require(by_id[asset_id]['name'] == source and destination not in indexed,
                'Rollback name conflict: ' + destination)
        after, error = self.write_and_read('PATCH', release_path() + '/assets/' + str(asset_id),
                                          {'name': destination})
        _, by_id = self.recoverable(after)
        require(by_id[asset_id]['name'] == destination,
                'Rollback rename not confirmed for ID ' + str(asset_id) + error)

    def verify_originals(self, release):
        indexed, _ = self.recoverable(release)
        require(all(indexed.get(name, {}).get('id') == self.old[name]['id'] for name in NAMES),
                'Both original formal names have not been restored')
        return indexed

    def rollback(self):
        current = self.snapshot()  # reconcile first, never undo from assumed state
        indexed, by_id = self.recoverable(current)
        # Vacate only our verified replacements, never delete a formal asset.
        for name, new in self.new.items():
            asset = by_id.get(new['id'])
            if asset is not None and asset['name'] == name:
                destination = self.pending[name]
                if destination in indexed:
                    destination += '.rollback-' + str(new['id'])
                self.recovery_names[new['id']] = destination
                self.recovery_rename(new['id'], name, destination)
                indexed, by_id = self.recoverable(self.snapshot())
        for name, old in self.old.items():
            if by_id[old['id']]['name'] != name:
                self.recovery_rename(old['id'], self.backup[name], name)
                indexed, by_id = self.recoverable(self.snapshot())
        current = self.snapshot()
        self.verify_originals(current)
        old_body = release_body(self.before)
        external_body = release_body(current) not in (old_body, self.desired_body)
        if release_body(current) != old_body and not external_body:
            after, error = self.write_and_read('PATCH', self.base, {'body': old_body})
            self.verify_originals(after)
            require(release_body(after) == old_body, 'Original body restoration not confirmed' + error)
        # A foreign body is not ours to overwrite. Original assets can still be restored.
        # Only known IDs with this transaction's pending names AND exact verified
        # payload identity may be removed; unverified POST outcomes are retained.
        for name, new in self.new.items():
            current = self.snapshot()
            self.verify_originals(current)
            asset = {a['id']: a for a in current['assets']}.get(new['id'])
            if asset is None:
                continue
            require(asset['name'] in (self.pending[name], self.recovery_names.get(new['id'])),
                    'Refusing to clean an asset outside our pending names')
            after, error = self.write_and_read('DELETE', release_path() + '/assets/' + str(new['id']))
            self.verify_originals(after)
            require(new['id'] not in {a['id'] for a in after['assets']},
                    'Originals restored but pending cleanup not confirmed' + error)
        self.verify_originals(self.snapshot())
        return 'Both original IDs/digests/formal names restored; verified own pending assets cleaned.' + (
            ' External release body preserved; review it manually.' if external_body else ' Original body restored.')

    def inventory(self):
        try:
            current = self.snapshot()
            known = {a['id'] for a in (*self.old.values(), *self.new.values())}
            retained = [{k: a.get(k) for k in ('id', 'name', 'digest', 'size', 'state')}
                        for a in current['assets']
                        if a['id'] in known or a['name'] in NAMES or self.token in a['name']]
            return 'Observed retained assets: ' + json.dumps(retained, sort_keys=True)
        except Exception as exc:
            return ('Current server state unavailable (' + type(exc).__name__
                    + '); retain ALL assets. Transaction=' + self.token
                    + '; known old IDs=' + str([a['id'] for a in self.old.values()])
                    + '; known new IDs=' + str([a['id'] for a in self.new.values()]))

    def execute(self):
        # Preflight pins old IDs, names, digests, sizes, states and other identity
        # fields, plus release metadata/body. A stale build cannot start a swap.
        initial = asset_index(self.state())
        require(not any(n in initial for n in (*self.pending.values(), *self.backup.values())),
                'Transaction name collision before first write')
        try:
            for name in NAMES:
                self.upload(name)
            # All old assets stay recoverable: rename BOTH to unique backups,
            # then promote BOTH new IDs. There is no delete-before-replace path.
            for name in NAMES:
                self.rename(self.old[name], self.backup[name])
            for name in NAMES:
                self.rename(self.new[name], name)
            self.verify_formal(self.state())
            self.update_body()
            for name in NAMES:
                self.delete_backup(name)
            return self.verify_formal(self.state())
        except Exception as cause:
            try:
                outcome = self.rollback()
            except Exception as recovery_error:
                outcome = ('Automatic rollback incomplete: ' + str(recovery_error)
                           + '. ALL remaining recovery assets are retained. '
                           'Do not blindly rerun; inspect the IDs/names below. '
                           'If backup deletion had already succeeded, the verified '
                           'new pair/body may be published and full rollback is impossible.')
            raise PublishError('Publication failed: ' + str(cause) + '\n' + outcome
                               + '\n' + self.inventory()) from cause


def publication_body(release, metadata):
    marker = '<!-- android-arm64-build -->'
    body = release_body(release).split(marker, 1)[0].rstrip()
    notes = f'''{marker}
## Android ARM64 更新

- 发布本地已回归验证的 COUI 界面、播放器、关注/历史与同步修复。
- 修复线路/清晰度侧栏挖孔留白、选中圆角及文字跳行。
- 已回退后台仅音频：前后台切换不再主动关闭或恢复视频轨；保留后台服务、通知暂停和画中画。
- GitHub Actions 从源码构建并运行全量回归测试；签名证书与前版一致。
- APK 构建提交：[`{metadata['commit'][:12]}`](https://github.com/{os.environ['GITHUB_REPOSITORY']}/commit/{metadata['commit']})
- [构建与测试记录]({metadata['run_url']})
- APK 文件 SHA-256：`{metadata['sha256']}`（仅用于校验上述 APK 二进制，不是源码归档摘要）

版本与既有 Release 标签保持 1.8.15；APK 来源为上述新提交，原标签未移动。
GitHub 自动生成的 Source code (zip) / Source code (tar.gz) 仍对应原 1.8.15 标签，
不是本次 APK 新提交的源码快照，其摘要也不等于 APK SHA-256。
本次 APK 对应源码请使用上面的构建提交链接；SHA256SUMS 校验的是 APK 文件。
'''
    return (body + '\n\n' if body else '') + notes


def publish():
    before = json.loads((Path(os.environ['RUNNER_TEMP']) / 'slive-release-before.json').read_text())
    payloads = {name: (OUT / name).read_bytes() for name in NAMES}
    metadata = json.loads((OUT / 'build-metadata.json').read_text())
    digest = hashlib.sha256(payloads[APK_NAME]).hexdigest()
    require(metadata['sha256'] == digest and metadata['apk'] == APK_NAME
            and metadata['commit'] == os.environ['GITHUB_SHA'], 'Build metadata/source mismatch')
    require(payloads['SHA256SUMS'] == (digest + '  ' + APK_NAME + '\n').encode(),
            'SHA256SUMS does not match the APK to be published')
    require(before['tag_name'] == os.environ['RELEASE_TAG'] == '1.8.15' and not before['draft'],
            'Invalid/stale preflight release')
    run_id, attempt = os.environ['GITHUB_RUN_ID'], os.environ['GITHUB_RUN_ATTEMPT']
    require(re.fullmatch(r'[0-9]+', run_id) and re.fullmatch(r'[0-9]+', attempt),
            'Invalid workflow run ID/attempt')
    token = run_id + '-' + attempt + '-' + secrets.token_hex(12)
    final = ReleaseTransaction(before, payloads, publication_body(before, metadata), token).execute()
    summary = (f"Release updated: {final['html_url']}\n\nAPK build commit: `{metadata['commit']}`"
               f"\n\nAPK binary SHA-256: `{digest}`\n\n"
               'The unchanged 1.8.15 tag Source code ZIP/TAR archives are NOT the new APK source snapshot.\n')
    with Path(os.environ['GITHUB_STEP_SUMMARY']).open('a') as output:
        output.write(summary)
    print(summary)


if __name__ == '__main__':
    operations = {'preflight': preflight, 'signing': signing, 'verify': verify, 'publish': publish}
    operations[sys.argv[1]]()
