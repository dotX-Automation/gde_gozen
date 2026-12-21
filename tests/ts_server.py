import socket, sys, time, threading
data = open(sys.argv[1], 'rb').read()
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 9998)); s.listen(5)
n = 0
def serve(c, delay):
    time.sleep(delay)
    try:
        c.sendall(data); time.sleep(10)
    except Exception: pass
    c.close()
while True:
    c, _ = s.accept(); n += 1
    threading.Thread(target=serve, args=(c, 2.0 if n == 2 else 0), daemon=True).start()
