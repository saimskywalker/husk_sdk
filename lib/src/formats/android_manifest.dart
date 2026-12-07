import 'dart:convert';

import 'package:xml/xml.dart';

/// The parts of an AAR's `AndroidManifest.xml` that `doctor` shows.
typedef AndroidManifestInfo = ({
  String? package,
  String? versionName,
  String? minSdk,
});

/// Parses the text manifest that an AAR carries. Throws [FormatException]
/// when it is not UTF-8 or not XML.
AndroidManifestInfo parseAndroidManifest(List<int> bytes) {
  final XmlDocument xml;
  try {
    xml = XmlDocument.parse(utf8.decode(bytes));
  } on XmlException catch (e) {
    throw FormatException(e.message);
  }
  final manifest = xml.rootElement;
  final usesSdk = manifest.findElements('uses-sdk').firstOrNull;
  return (
    package: manifest.getAttribute('package'),
    versionName: _androidAttribute(manifest, 'versionName'),
    minSdk: usesSdk == null
        ? null
        : _androidAttribute(usesSdk, 'minSdkVersion'),
  );
}

const _androidNs = 'http://schemas.android.com/apk/res/android';

String? _androidAttribute(XmlElement element, String local) => element
    .attributes
    .where(
      (a) =>
          a.name.local == local &&
          (a.name.namespaceUri == _androidNs || a.name.prefix == 'android'),
    )
    .firstOrNull
    ?.value;
