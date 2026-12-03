"""Allow the integration test's local HTTP fixture, only in the emulator APK."""
from pathlib import Path
from xml.etree import ElementTree as ET

ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)
debug = Path("android/app/src/debug")
manifest = debug / "AndroidManifest.xml"
document = ET.parse(manifest)
application = document.find("application")
if application is None:
    application = ET.SubElement(document.getroot(), "application")
application.set(f"{{{ANDROID}}}networkSecurityConfig", "@xml/integration_network_security")
ET.SubElement(application, "meta-data", {
    f"{{{ANDROID}}}name": "io.flutter.embedding.android.EnableImpeller",
    f"{{{ANDROID}}}value": "false",
})
document.write(manifest, encoding="utf-8")
security = debug / "res/xml/integration_network_security.xml"
security.parent.mkdir(parents=True, exist_ok=True)
security.write_text(
    '<network-security-config><domain-config cleartextTrafficPermitted="true">'
    '<domain>127.0.0.1</domain></domain-config></network-security-config>\n',
    encoding="utf-8",
)
