"""Log in to a local Wasla service over its direct port and report the result.

Usage: python login_test.py <password> [port]
Prints ACCEPTED, WRONG_PASSWORD or ERROR:<text> and exits 0, 2 or 1.
"""
import hashlib
import socket
import struct
import sys
import time

import message_pb2 as pb


def send(sock, msg):
    data = msg.SerializeToString()
    n = len(data)
    if n <= 0x3F:
        head = struct.pack("<B", n << 2)
    elif n <= 0x3FFF:
        head = struct.pack("<H", (n << 2) | 0x1)
    elif n <= 0x3FFFFF:
        h = (n << 2) | 0x2
        head = struct.pack("<HB", h & 0xFFFF, h >> 16)
    else:
        head = struct.pack("<I", (n << 2) | 0x3)
    sock.sendall(head + data)


def read_exact(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("connection closed by Wasla")
        buf += chunk
    return buf


def recv(sock):
    first = read_exact(sock, 1)
    head_len = (first[0] & 0x3) + 1
    raw = first + read_exact(sock, head_len - 1)
    n = int.from_bytes(raw.ljust(4, b"\0"), "little") >> 2
    msg = pb.Message()
    msg.ParseFromString(read_exact(sock, n))
    return msg


def login(password, port):
    sock = socket.create_connection(("127.0.0.1", port), timeout=30)
    try:
        deadline = time.time() + 30
        salt = challenge = None
        while time.time() < deadline and salt is None:
            m = recv(sock)
            kind = m.WhichOneof("union")
            if kind == "signed_id":
                # The service offers a key exchange; an empty public key keeps
                # this local test session unencrypted.
                out = pb.Message()
                out.public_key.SetInParent()
                send(sock, out)
            elif kind == "hash":
                salt, challenge = m.hash.salt, m.hash.challenge
            elif kind == "login_response" and m.login_response.WhichOneof("union") == "error":
                return "ERROR:" + m.login_response.error
        if salt is None:
            return "ERROR:no password challenge received"

        h1 = hashlib.sha256(password.encode() + salt.encode()).digest()
        answer = hashlib.sha256(h1 + challenge.encode()).digest()
        out = pb.Message()
        lr = out.login_request
        lr.username = "127.0.0.1"  # direct IP access, not an ID
        lr.password = answer
        lr.my_id = "wasla-ci-test"
        lr.my_name = "wasla-ci-test"
        lr.my_platform = "Windows"
        lr.version = "1.5.5"
        send(sock, out)

        while time.time() < deadline:
            m = recv(sock)
            if m.WhichOneof("union") != "login_response":
                continue
            r = m.login_response
            if r.WhichOneof("union") == "peer_info":
                return "ACCEPTED"
            err = r.error
            if err == "Wrong Password":
                return "WRONG_PASSWORD"
            return "ERROR:" + err
        return "ERROR:no login response"
    finally:
        sock.close()


if __name__ == "__main__":
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 21118
    try:
        result = login(sys.argv[1], port)
    except Exception as e:  # noqa: BLE001
        result = "ERROR:%s" % e
    print(result)
    sys.exit(0 if result.startswith("ACCEPTED") else 2 if result == "WRONG_PASSWORD" else 1)
