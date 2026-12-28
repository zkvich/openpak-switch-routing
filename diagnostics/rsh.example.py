#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""rsh.py -- маленький SSH-клиент для сервера 192.168.10.42.

Примеры:
    python rsh.py run "ip a; ip route"
    python rsh.py run "cat /etc/minidlna.conf"
    python rsh.py put ssdp-relay/ssdp-relay.py /opt/ssdp-relay/ssdp-relay.py
    python rsh.py put ssdp-relay/diagnose.sh /opt/ssdp-relay/diagnose.sh
    python rsh.py get /var/log/syslog ./syslog
"""
import os
import sys
import io
import paramiko

HOST = os.environ.get("OPENPAK_GATEWAY_HOST", "192.168.10.42")
PORT = int(os.environ.get("OPENPAK_GATEWAY_PORT", "22"))
USER = os.environ.get("OPENPAK_GATEWAY_USER", "root")
PASSWORD = os.environ.get("OPENPAK_GATEWAY_PASSWORD", "")


def connect():
    if not PASSWORD:
        raise SystemExit("Set OPENPAK_GATEWAY_PASSWORD before running this script")
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(HOST, port=PORT, username=USER, password=PASSWORD,
              timeout=15, banner_timeout=20, auth_timeout=20,
              look_for_keys=False, allow_agent=False)
    return c


def run(cmd, timeout=900):
    c = connect()
    try:
        stdin, stdout, stderr = c.exec_command(cmd, timeout=timeout)
        out = stdout.read().decode("utf-8", "replace")
        err = stderr.read().decode("utf-8", "replace")
        rc = stdout.channel.recv_exit_status()
        return rc, out, err
    finally:
        c.close()


def put(local, remote):
    c = connect()
    try:
        sftp = c.open_sftp()
        # удалённые каталоги создаём при необходимости
        d = remote.rsplit("/", 1)[0]
        if d and d != remote:
            try:
                sftp.stat(d)
            except IOError:
                parts = d.strip("/").split("/")
                cur = ""
                for p in parts:
                    cur += "/" + p
                    try:
                        sftp.stat(cur)
                    except IOError:
                        sftp.mkdir(cur)
        sftp.put(local, remote)
        sftp.close()
        print("uploaded %s -> %s" % (local, remote))
    finally:
        c.close()


def get(remote, local):
    c = connect()
    try:
        sftp = c.open_sftp()
        sftp.get(remote, local)
        sftp.close()
        print("downloaded %s -> %s" % (remote, local))
    finally:
        c.close()


def script(local):
    """Загрузить локальный bash-скрипт и выполнить его удалённо.

    Так обходим проблемы с экранированием $ и кавычек в PowerShell.
    """
    import os
    remote = "/tmp/_rsh_%s.sh" % os.path.basename(local).replace(" ", "_")
    c = connect()
    try:
        sftp = c.open_sftp()
        sftp.put(local, remote)
        sftp.close()
        stdin, stdout, stderr = c.exec_command("bash %s" % remote, timeout=300)
        out = stdout.read().decode("utf-8", "replace")
        err = stderr.read().decode("utf-8", "replace")
        rc = stdout.channel.recv_exit_status()
        if out:
            sys.stdout.write(out)
        if err:
            sys.stderr.write(err)
        return rc
    finally:
        c.close()


def run_script(local, remote=None):
    """Загрузить локальный файл и выполнить его удалённо через bash.
    
    Если remote не указан, используется временный путь в /tmp с ASCII-именем.
    """
    import os
    
    if remote is None:
        # Generate ASCII-safe temp path from local filename
        base = os.path.basename(local)
        ascii_base = "".join(c for c in base if ord(c) < 128)
        remote = "/tmp/_rsh_%s.sh" % ascii_base
    
    c = connect()
    try:
        sftp = c.open_sftp()
        sftp.put(local, remote)
        sftp.close()
        stdin, stdout, stderr = c.exec_command("bash %s" % remote, timeout=300)
        out = stdout.read().decode("utf-8", "replace")
        err = stderr.read().decode("utf-8", "replace")
        rc = stdout.channel.recv_exit_status()
        if out:
            sys.stdout.write(out)
        if err:
            sys.stderr.write(err)
        return rc
    finally:
        c.close()


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    action = sys.argv[1]
    if action == "run":
        cmd = sys.argv[2] if len(sys.argv) > 2 else "true"
        rc, out, err = run(cmd)
        if out:
            sys.stdout.write(out)
        if err:
            sys.stderr.write(err)
        return rc
    if action == "script":
        return script(sys.argv[2])
    if action == "put":
        put(sys.argv[2], sys.argv[3])
        return 0
    if action == "get":
        get(sys.argv[2], sys.argv[3])
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
