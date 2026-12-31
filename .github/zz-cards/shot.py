import asyncio, sys, time, websockets
async def main(port, out):
    for _ in range(40):
        try:
            async with websockets.connect(f'ws://127.0.0.1:{port}', max_size=None) as ws:
                last = None; end = time.time() + 15
                while time.time() < end:
                    try: m = await asyncio.wait_for(ws.recv(), 3)
                    except asyncio.TimeoutError:
                        if last: break
                        continue
                    if isinstance(m, bytes):
                        i = m.find(b'\xff\xd8'); print('frame', len(m), i, m[:40].hex())
                        if i >= 0: last = m[i:]
                    else: print('text', m[:200])
                if last: open(out, 'wb').write(last); print('saved', len(last))
                return
        except (OSError, websockets.ConnectionClosed) as e: print(repr(e)[:80]); await asyncio.sleep(0.5)
    print('never connected')
asyncio.run(main(sys.argv[1], sys.argv[2]))
