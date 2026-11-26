#!/usr/bin/env python3
"""Send one command to a QEMU machine protocol (QMP) socket and print the answer.

    qmp.py <socket> <command> [json arguments]

docs/capture.sh uses it for "screendump", which makes QEMU write the guest's screen to a file.
"""
import json
import socket
import sys
import time


def main():
    path, command = sys.argv[1], sys.argv[2]
    arguments = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None

    sock = socket.socket(socket.AF_UNIX)
    for _ in range(100):
        try:
            sock.connect(path)
            break
        except OSError:
            time.sleep(0.1)
    else:
        sys.exit("cannot connect to " + path)
    stream = sock.makefile("rw")
    stream.readline()  # greeting

    def call(name, args=None):
        message = {"execute": name}
        if args:
            message["arguments"] = args
        stream.write(json.dumps(message) + "\n")
        stream.flush()
        while True:
            answer = json.loads(stream.readline())
            if "return" in answer or "error" in answer:
                return answer

    call("qmp_capabilities")
    answer = call(command, arguments)
    print(json.dumps(answer))
    sys.exit(1 if "error" in answer else 0)


if __name__ == "__main__":
    main()
