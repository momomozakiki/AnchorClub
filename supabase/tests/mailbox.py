"""A mail server that delivers nowhere: writes each email it gets into a file, for run_email_tests.sh. Standard library only.
  python3 mailbox.py <port> <folder>"""
import socketserver, sys, time
from pathlib import Path

port, box = int(sys.argv[1]), Path(sys.argv[2])


class One(socketserver.StreamRequestHandler):
    def handle(self):
        say = lambda t: self.wfile.write((t + "\r\n").encode())
        say("220 mailbox")
        while line := self.rfile.readline():
            word = line.decode("latin1").strip().upper()
            if word.startswith("EHLO"):
                say("250-mailbox"); say("250 8BITMIME")
            elif word == "DATA":
                say("354 go on")
                text = b""
                while (l := self.rfile.readline()) != b".\r\n":
                    text += l
                (box / f"{time.time_ns()}.eml").write_bytes(text)
                say("250 kept")
            elif word == "QUIT":
                say("221 bye"); return
            else:
                say("250 fine")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = daemon_threads = True


Server(("0.0.0.0", port), One).serve_forever()
