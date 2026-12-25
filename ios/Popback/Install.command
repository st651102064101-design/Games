#!/usr/bin/python3
"""Build and install on one paired iPhone or iPad, using the owner's Xcode account."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

PROJECT = Path(__file__).resolve().with_name("Popback.xcodeproj")
RUN = ["/usr/bin/xcrun", "devicectl"]


def output(*args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


def signing_teams():
    # Match the public certificate against identities with a usable private key.
    # No private keys are read by this script.
    security = "/usr/bin/security"
    valid = output(security, "find-identity", "-v", "-p", "codesigning")
    certs = subprocess.run([security, "find-certificate", "-a", "-c",
                            "Apple Development", "-p"], stdout=subprocess.PIPE)
    teams = set()
    for cert in re.findall(rb"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----",
                           certs.stdout, re.S):
        meta = output("/usr/bin/openssl", "x509", "-noout", "-fingerprint", "-sha1",
                      "-nameopt", "RFC2253", "-subject", data=cert + b"\n")
        subject = re.search(rb"(?:^|,)OU=([A-Z0-9]{10})(?:,|$)", meta, re.M)
        fingerprint = re.search(rb"=([A-F0-9:]{59})", meta, re.I)
        if subject and fingerprint and fingerprint[1].replace(b":", b"").upper() in valid.upper():
            teams.add(subject[1].decode("ascii"))
    return teams


def devices(folder):
    filename = folder / "paired.json"
    output(*RUN, "list", "devices", "--timeout", "18", "--json-output", str(filename))
    choices = []
    for entry in json.loads(filename.read_bytes())["result"]["devices"]:
        hw = entry.get("hardwareProperties", {})
        if (hw.get("reality") == "physical" and hw.get("platform") == "iOS"
                and hw.get("deviceType") in ("iPhone", "iPad")
                and entry.get("connectionProperties", {}).get("pairingState") == "paired"
                and entry.get("deviceProperties", {}).get("developerModeStatus") == "enabled"):
            choices.append((hw["marketingName"], hw["udid"]))
    return sorted(choices)


def choose(items):
    if not items:
        raise SystemExit("ต่อ iPhone หรือ iPad ปลดล็อก กดเชื่อถือ Mac และเปิด Developer Mode ก่อนลองอีกครั้ง")
    print("เลือกเครื่องที่ปลดล็อกและเชื่อมต่อกับ Mac อยู่")
    for n, (model, udid) in enumerate(items, 1):
        print(f"  {n}. {model}  (…{udid[-4:]})")
    line = input("พิมพ์หมายเลขแล้วกด Return หรือเว้นว่างเพื่อยกเลิก  ").strip()
    if not line.isdecimal() or not 1 <= int(line) <= len(items):
        raise SystemExit("ยกเลิกแล้ว")
    return items[int(line)-1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="Check tools and pairing without building or installing")
    mode.add_argument("--build-only", action="store_true", help="Check a signed build without installing")
    args = parser.parse_args()
    if not PROJECT.is_dir():
        raise SystemExit("แตกไฟล์ ZIP ทั้งโฟลเดอร์ก่อนเปิด Install.command")
    print(output("/usr/bin/xcrun", "xcodebuild", "-version").decode().splitlines()[0], flush=True)
    with TemporaryDirectory(prefix="Popback-") as work:
        folder = Path(work)
        teams = signing_teams()
        paired = devices(folder)
        if args.check:
            print(f"ทีมที่ใช้ลงนามได้ {len(teams)} ทีม")
            print("อุปกรณ์ที่จับคู่แล้ว", ", ".join(model for model, _ in paired) or "ยังไม่พบเครื่อง")
            return int(len(teams) != 1 or not paired)
        if len(teams) != 1:
            print("เลือกบัญชี Apple ใน Xcode แล้วเลือก Popback → Signing & Capabilities → Team จากนั้นกด Run")
            subprocess.run(["/usr/bin/open", str(PROJECT)], check=True)
            return 1
        destination = "generic/platform=iOS"
        if not args.build_only:
            model, target = choose(paired)
            destination = "platform=iOS,id=" + target
        print("กำลังสร้าง Popback ด้วย Xcode…", flush=True)
        build = ["/usr/bin/xcrun", "xcodebuild", "-quiet", "-project", str(PROJECT),
                 "-scheme", "Popback", "-configuration", "Release", "-destination", destination,
                 "-derivedDataPath", work, "DEVELOPMENT_TEAM=" + teams.pop()]
        if not args.build_only:
            build.extend(["-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration"])
        subprocess.run(build + ["build"], check=True)
        app = folder / "Build/Products/Release-iphoneos/Popback.app"
        output("/usr/bin/codesign", "--verify", "--deep", "--strict", str(app))
        meta = plistlib.loads((app / "Info.plist").read_bytes())
        version = meta["CFBundleShortVersionString"]
        if args.build_only:
            print("สร้างและตรวจลายเซ็น Popback", version, "สำเร็จ")
            return 0
        print("กำลังติดตั้งบน", model, flush=True)
        output(*RUN, "device", "install", "app", "--device", target, str(app), "--timeout", "120")
        print("ติดตั้ง Popback", version, "สำเร็จ", flush=True)
        try:
            output(*RUN, "device", "process", "launch", "--device", target,
                   meta["CFBundleIdentifier"], "--timeout", "25")
        except subprocess.CalledProcessError:
            print("ปลดล็อกเครื่องแล้วเปิด Popback จากหน้าจอหลัก หากเครื่องถาม ให้เชื่อถือนักพัฒนาในการตั้งค่า")
        return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError):
        sys.exit("ตรวจ Xcode และการเชื่อมต่อ หรือเปิด Popback.xcodeproj เลือก Team และเครื่อง แล้วกด Run")
    except (KeyboardInterrupt, EOFError):
        sys.exit("ยกเลิกแล้ว")
