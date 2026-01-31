import os
import boto3

ec2 = boto3.client("ec2")

TAG_KEY = os.environ.get("TAG_KEY", "RunSchedule")
TAG_VALUE = os.environ.get("TAG_VALUE", "OfficeHours-IST-8to5-MonFri")

def get_instances_states_by_tag():
    filters = [
        {"Name": f"tag:{TAG_KEY}", "Values": [TAG_VALUE]},
        {"Name": "instance-state-name", "Values": ["pending", "running", "stopping", "stopped"]},
    ]

    paginator = ec2.get_paginator("describe_instances")
    states = {}

    for page in paginator.paginate(Filters=filters):
        for res in page.get("Reservations", []):
            for inst in res.get("Instances", []):
                states[inst["InstanceId"]] = inst["State"]["Name"]

    return states

def lambda_handler(event, context):
    desired = (event.get("desiredState") or "").lower().strip()

    if desired not in ("running", "stopped"):
        return {
            "allOk": False,
            "states": {},
            "error": "desiredState must be running or stopped"
        }

    states = get_instances_states_by_tag()

    # If no instances match tag, decide how you want to treat it.
    # Common options:
    # - allOk=True (nothing to enforce)
    # - allOk=False (misconfiguration)
    if not states:
        return {
            "allOk": True,
            "states": {},
            "note": "No instances matched tag (treating as OK)",
            "tag": f"{TAG_KEY}={TAG_VALUE}",
            "desiredState": desired
        }

    all_ok = all(state == desired for state in states.values())

    return {
        "allOk": all_ok,
        "states": states,
        "desiredState": desired,
        "tag": f"{TAG_KEY}={TAG_VALUE}",
        "matchedCount": len(states)
    }
