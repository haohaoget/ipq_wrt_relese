"""Run on a LAN client behind the OpenWrt router with iOS loopback enabled."""

import os
import socket

ENDPOINT = "10.7.0.1"


def check_udp():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
        client.settimeout(3)
        client.bind(("", 0))
        port = client.getsockname()[1]
        client.connect((ENDPOINT, port))
        for size in (31, 1472, 1473, 5000):
            data = os.urandom(size)
            client.send(data)
            received, peer = client.recvfrom(8192)
            if peer != (ENDPOINT, port) or received != data:
                raise RuntimeError(f"UDP reflection mismatch for {size} bytes from {peer}")
        return client.getsockname()[0]


def check_tcp(address):
    with socket.socket() as server, socket.socket() as client:
        server.settimeout(3)
        client.settimeout(3)
        server.bind((address, 0))
        server.listen(1)
        client.bind((address, 0))
        client.connect((ENDPOINT, server.getsockname()[1]))
        conn, peer = server.accept()
        with conn:
            if peer != (ENDPOINT, client.getsockname()[1]):
                raise RuntimeError(f"Unexpected TCP peer {peer}")
            conn.settimeout(3)
            for sender, receiver in ((client, conn), (conn, client)):
                data = os.urandom(8192)
                sender.sendall(data)
                sender.shutdown(socket.SHUT_WR)
                with receiver.makefile("rb") as stream:
                    if stream.read(len(data)) != data:
                        raise RuntimeError("TCP reflection mismatch")


if __name__ == "__main__":
    lan_ip = check_udp()
    print(f"PASS UDP reflection including fragmented packets on {lan_ip}")
    check_tcp(lan_ip)
    print(f"PASS bidirectional TCP reflection via {ENDPOINT}")
