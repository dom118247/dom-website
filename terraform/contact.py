import json
import os
import re

import boto3

ses = boto3.client("ses")
ssm = boto3.client("ssm")
reasons = {"Job opportunity", "Project collaboration", "Cyber security question", "Networking", "Other"}


def reply(code):
    return {"statusCode": code, "body": json.dumps({"sent": code == 200})}


def handler(event, context):
    headers = event.get("headers", {})
    if headers.get("origin") not in os.environ["ORIGINS"].split(","):
        return reply(403)
    raw = event.get("body") or ""
    if len(raw) > 25000 or headers.get("content-type", "").split(";")[0] != "application/json":
        return reply(400)
    try:
        data = json.loads(raw)
    except ValueError:
        return reply(400)
    if not isinstance(data, dict) or data.get("website"):
        return reply(400)
    for key, limit in (("name", 80), ("email", 254), ("message", 3000), ("reason", 50)):
        value = data.get(key)
        if not isinstance(value, str) or not value.strip() or len(value) > limit or "\x00" in value:
            return reply(400)
    name, email, reason = data["name"].strip(), data["email"].strip(), data["reason"]
    if reason not in reasons or re.search(r"[\r\n]", name):
        return reply(400)
    if not re.fullmatch(r"[a-zA-Z0-9_.+%-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,63}", email):
        return reply(400)
    body = f"From: {name} <{email}>\nReason: {reason}\n\n{data['message'].strip()}"
    try:
        recipient = ssm.get_parameter(
            Name="/dom-website/contact-email", WithDecryption=True
        )["Parameter"]["Value"]
        ses.send_email(
            Source=recipient, Destination={"ToAddresses": [recipient]},
            ReplyToAddresses=[email],
            Message={"Subject": {"Data": f"Website contact - {reason}"},
                     "Body": {"Text": {"Data": body, "Charset": "UTF-8"}}},
        )
    except Exception:
        return reply(502)
    return reply(200)
