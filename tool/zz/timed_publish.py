"""TEMPORARY: makes a prepared draft release public at an exact time.

usage: timed_publish.py test|publish TAG UTC_TIME DELAY
test: makes its own draft, edits it at the time (it stays a draft), removes it.
"""
import datetime as dt, email.utils, http.client, json, os, sys, time

MODE, TAG, AT, DELAY = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
REPO = os.environ['GITHUB_REPOSITORY']
T = dt.datetime.strptime(AT, '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=dt.timezone.utc).timestamp()
HEAD = {'Authorization': 'Bearer ' + os.environ['GH_TOKEN'], 'Accept': 'application/vnd.github+json',
        'User-Agent': 'timed-publish', 'X-GitHub-Api-Version': '2022-11-28'}
conn = None

def stamp(t=None):
    return dt.datetime.fromtimestamp(time.time() if t is None else t, dt.timezone.utc).strftime('%H:%M:%S.%f')[:-3]

def log(*a): print(stamp(), *a, flush=True)

def call(method, path, body=None):
    global conn
    for attempt in range(2):
        try:
            if conn is None: conn = http.client.HTTPSConnection('api.github.com', timeout=20)
            conn.request(method, path, json.dumps(body) if body is not None else None, HEAD)
            r = conn.getresponse(); data = r.read()
            return r.status, r.headers, json.loads(data) if data else None
        except (OSError, http.client.HTTPException) as e:
            conn = None
            # Only a repeatable request is sent twice here
            if attempt or method != 'GET': return 0, {}, {'message': repr(e)}

def find():
    for page in (1, 2):
        s, _, rs = call('GET', f'/repos/{REPO}/releases?per_page=100&page={page}')
        if s != 200: raise SystemExit(f'list: {s} {rs}')
        for r in rs:
            if r['tag_name'] == TAG: return r

def check(r):
    bad = [a['name'] for a in r['assets'] if a['state'] != 'uploaded' or not a['size']]
    log('release', r['id'], 'draft', r['draft'], 'prerelease', r['prerelease'], 'target', r['target_commitish'],
        'assets', len(r['assets']), 'body', len(r['body'] or ''))
    if MODE == 'publish' and (len(r['assets']) != 12 or bad or not r['prerelease'] or not r['body']):
        raise SystemExit(f'draft is not complete: {bad}')

def server_offset():
    """Server clock minus ours, from the moment its Date header changes second."""
    last, end = None, time.time() + 3
    while time.time() < end:
        a = time.time(); s, h, _ = call('GET', '/rate_limit'); b = time.time()
        d = email.utils.parsedate_to_datetime(h['Date']).timestamp() if h.get('Date') else None
        if last is not None and d is not None and d == last + 1: return d - (a + b) / 2, (b - a) / 2
        last = d
    return 0.0, 9.0

def main():
    if MODE == 'test':
        s, _, r = call('POST', f'/repos/{REPO}/releases', {'tag_name': TAG, 'target_commitish': os.environ['TARGET'],
                       'name': 'timing test', 'body': 'test', 'draft': True, 'prerelease': True})
        if s != 201: raise SystemExit(f'create: {s} {r}')
        # Would the token be allowed to put a tag on an older commit with other workflow files?
        s, _, x = call('POST', f'/repos/{REPO}/git/refs', {'ref': 'refs/zz-timed/test', 'sha': os.environ['TARGET']})
        log('ref on an older commit:', s, '' if s == 201 else x)
        if s == 201: log('ref removed:', call('DELETE', f'/repos/{REPO}/git/refs/zz-timed/test')[0])
    else:
        r = find()
        if not r: raise SystemExit(f'{TAG}: no such release')
    check(r); rid = r['id']
    log('waiting for', AT, 'left', round(T - time.time()), 's')
    if T - time.time() > 6 * 3600 - 600: raise SystemExit('too far away for one job')
    while T - time.time() > 60: time.sleep(min(300, T - time.time() - 55)); log('left', round(T - time.time()), 's')
    if MODE == 'publish': check(find())
    off, err = server_offset(); log(f'server clock offset {off:+.3f} s, +-{err:.3f}')
    if not abs(off) < 2: off = 0.0
    while T - time.time() > 1.5: time.sleep(0.2)
    call('GET', '/rate_limit')                      # keep the connection warm
    go = T + DELAY - min(off, 0.0)                  # never early on either clock
    while time.time() < go: time.sleep(max(0, min(0.02, go - time.time())))
    body = {'draft': MODE == 'test', 'prerelease': True, 'make_latest': 'false'}
    if MODE == 'test': body['body'] = 'edited at the time'
    while time.time() < T + 900:
        if DELAY >= 1:                              # backup: only if still a draft
            s, _, now = call('GET', f'/repos/{REPO}/releases/{rid}')
            if s == 200 and not now['draft'] and MODE == 'publish':
                log('already public, published_at', now['published_at']); break
        a = time.time(); s, h, now = call('PATCH', f'/repos/{REPO}/releases/{rid}', body)
        log(f'sent {stamp(a)} status {s} took {time.time() - a:.3f} Date {h.get("Date")}')
        if s == 200 and now['draft'] == body['draft']:
            log('published_at', now['published_at'], 'updated_at', now.get('updated_at'), now['html_url']); break
        log(now); time.sleep(0.5)
    else: raise SystemExit('gave up')
    if MODE == 'test': log('test draft removed:', call('DELETE', f'/repos/{REPO}/releases/{rid}')[0])

main()
