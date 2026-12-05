#!/usr/bin/env python3
"""Inject required Android & iOS permissions after `flutter create`."""

import argparse
import os
import plistlib
import xml.etree.ElementTree as ET

ANDROID_MANIFEST = os.path.join("android", "app", "src", "main", "AndroidManifest.xml")
IOS_INFO_PLIST = os.path.join("ios", "Runner", "Info.plist")

REQUIRED_ANDROID_PERMISSIONS = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_BACKGROUND_LOCATION",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_LOCATION",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.WAKE_LOCK",
]


def configure_android() -> None:
    if not os.path.exists(ANDROID_MANIFEST):
        print(f"Skip Android: {ANDROID_MANIFEST} not found.")
        return

    android_ns = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", android_ns)

    tree = ET.parse(ANDROID_MANIFEST)
    root = tree.getroot()

    existing_perms = {
        elem.attrib.get(f"{{{android_ns}}}name")
        for elem in root.findall("uses-permission")
    }

    insert_idx = 0
    for idx, child in enumerate(list(root)):
        if child.tag == "uses-permission":
            insert_idx = idx + 1

    for perm in REQUIRED_ANDROID_PERMISSIONS:
        if perm not in existing_perms:
            elem = ET.Element("uses-permission")
            elem.set(f"{{{android_ns}}}name", perm)
            root.insert(insert_idx, elem)
            insert_idx += 1

    app_elem = root.find("application")
    if app_elem is not None:
        bg_service_name = "id.flutter.flutter_background_service.BackgroundService"
        service_elem = None
        for svc in app_elem.findall("service"):
            if svc.attrib.get(f"{{{android_ns}}}name") == bg_service_name:
                service_elem = svc
                break
        if service_elem is None:
            service_elem = ET.SubElement(app_elem, "service")
            service_elem.set(f"{{{android_ns}}}name", bg_service_name)
        service_elem.set(f"{{{android_ns}}}foregroundServiceType", "location")

    ET.indent(tree, space="    ")
    tree.write(ANDROID_MANIFEST, encoding="utf-8", xml_declaration=True)
    print(f"Configured Android permissions in {ANDROID_MANIFEST}.")


def configure_ios() -> None:
    if not os.path.exists(IOS_INFO_PLIST):
        print(f"Skip iOS: {IOS_INFO_PLIST} not found.")
        return

    with open(IOS_INFO_PLIST, "rb") as f:
        plist_data = plistlib.load(f)

    plist_data["NSLocationWhenInUseUsageDescription"] = (
        "EnduranceAI 需要使用您的位置資訊，以即時記錄運動路線並分享給親友追蹤。"
    )
    plist_data["NSLocationAlwaysAndWhenInUseUsageDescription"] = (
        "EnduranceAI 需要在背景持續取得位置資訊，以確保您鎖定螢幕或切換應用程式時仍能穩定記錄運動軌跡與更新 LiveTrack。"
    )
    plist_data["NSLocationAlwaysUsageDescription"] = (
        "EnduranceAI 需要在背景持續取得位置資訊，以確保運動紀錄與 LiveTrack 不中斷。"
    )

    bg_modes = list(plist_data.get("UIBackgroundModes", []))
    for mode in ("location", "fetch"):
        if mode not in bg_modes:
            bg_modes.append(mode)
    plist_data["UIBackgroundModes"] = bg_modes

    bg_tasks = list(plist_data.get("BGTaskSchedulerPermittedIdentifiers", []))
    if "dev.flutter.background.refresh" not in bg_tasks:
        bg_tasks.append("dev.flutter.background.refresh")
    plist_data["BGTaskSchedulerPermittedIdentifiers"] = bg_tasks

    with open(IOS_INFO_PLIST, "wb") as f:
        plistlib.dump(plist_data, f, sort_keys=False)
    print(f"Configured iOS permissions in {IOS_INFO_PLIST}.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--android", action="store_true")
    parser.add_argument("--ios", action="store_true")
    args = parser.parse_args()

    if args.android:
        configure_android()
    if args.ios:
        configure_ios()


if __name__ == "__main__":
    main()
