#!/usr/bin/env python3
"""A small SMTP server for the tests: takes mail with a password and delivers it into Maildirs.

It listens on localhost only and keeps nothing but the test's mail. The recipient decides what happens:
refuse@ is refused, cut@ loses the connection once the text is there, bounce@ gets a delivery failure.
"""
import asyncio
import base64
import pathlib
import sys
import time
import uuid

PORT, ROOT = int(sys.argv[1]), pathlib.Path(sys.argv[2])
USER, PASSWORD = "ada@me.test.org", "pässword"


def deliver(user, data):
    # What dovecot reads: a finished file that appears in new/ in one step.
    name = f"{time.time_ns()}.{uuid.uuid4().hex}.test"
    folder = ROOT / user / "Maildir"
    for part in ("tmp", "new", "cur"):
        (folder / part).mkdir(parents=True, exist_ok=True)
        (folder / part).chmod(0o777)
    folder.chmod(0o777)
    (folder / "tmp" / name).write_bytes(data)
    (folder / "tmp" / name).chmod(0o666)
    (folder / "tmp" / name).rename(folder / "new" / name)


def bounce(recipient, original):
    headers = original.split(b"\r\n\r\n", 1)[0]
    return (
        b"From: Mail Delivery System <MAILER-DAEMON@mx.test.org>\r\nTo: " + USER.encode() + b"\r\n"
        b"Subject: Undelivered Mail Returned to Sender\r\nMessage-ID: <" + uuid.uuid4().hex.encode() + b"@mx.test.org>\r\n"
        b"MIME-Version: 1.0\r\nContent-Type: multipart/report; report-type=delivery-status; boundary=\"b\"\r\n\r\n"
        b"--b\r\n\r\nYour mail to " + recipient.encode() + b" could not be delivered.\r\n"
        b"--b\r\nContent-Type: message/delivery-status\r\n\r\nReporting-MTA: dns; mx.test.org\r\n\r\n"
        b"Final-Recipient: rfc822; " + recipient.encode() + b"\r\nAction: failed\r\nStatus: 5.1.1\r\n"
        b"--b\r\nContent-Type: text/rfc822-headers\r\n\r\n" + headers + b"\r\n--b--\r\n"
    )


async def serve(reader, writer):
    async def say(text):
        writer.write(text.encode() + b"\r\n")
        await writer.drain()

    signed_in, sender, recipient = False, None, None
    await say("220 test ready")
    while line := (await reader.readline()).decode(errors="replace").strip():
        verb = line.upper()
        if verb.startswith("EHLO"):
            await say("250-test\r\n250-8BITMIME\r\n250 AUTH PLAIN LOGIN")
        elif verb.startswith("AUTH PLAIN "):
            signed_in = base64.b64decode(line[11:]).decode() == f"\0{USER}\0{PASSWORD}"
            await say("235 welcome" if signed_in else "535 wrong password")
        elif verb == "QUIT":
            await say("221 bye")
            break
        elif verb == "RSET":
            await say("250 ok")
        elif not signed_in:
            await say("530 sign in first")
        elif verb.startswith("MAIL FROM:"):
            sender = line[10:].strip("<> ")
            await say("250 ok" if sender == USER else "553 not your address")
        elif verb.startswith("RCPT TO:"):
            recipient = line[8:].strip("<> ")
            await say("550 no such user" if recipient.startswith("refuse@") else "250 ok")
        elif verb == "DATA":
            await say("354 go on")
            lines = []
            while (part := await reader.readline()) not in (b".\r\n", b""):
                lines.append(part[1:] if part.startswith(b".") else part)
            data = b"".join(lines)
            if recipient.startswith("cut@"):
                break
            if recipient.startswith("bounce@"):
                deliver(USER, bounce(recipient, data))
            else:
                deliver("company", data)
            await say("250 taken")
        else:
            await say("502 what?")
    writer.close()


async def main():
    server = await asyncio.start_server(serve, "127.0.0.1", PORT)
    async with server:
        await server.serve_forever()


asyncio.run(main())
