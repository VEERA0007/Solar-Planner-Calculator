import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

/// One permission the app needs before its first screen opens.
class AppPerm {
  final String title;
  final String reason;
  final List<Permission> handlers; // mobile: each must be granted
  final bool isLocation;
  const AppPerm(this.title, this.reason, this.handlers, {this.isLocation = false});
}

/// Every permission the app uses, per platform. The welcome screen stays closed until all are granted.
class AppPermissions {
  static bool get _isMobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  // Android 13+ reads photos and videos separately; iOS covers both under the photo library.
  static List<Permission> get _mediaHandlers =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? [Permission.photos, Permission.videos] : [Permission.photos];

  static List<AppPerm> get list => [
        AppPerm('Location', 'Local sun hours, tariffs and the right grid for your place.',
            [Permission.locationWhenInUse], isLocation: true),
        AppPerm('Camera', 'Photograph the roof and meter for the site survey.', [Permission.camera]),
        AppPerm('Photos & videos', 'Attach site photos and videos for the 3D design and save exported drawings.', _mediaHandlers),
        AppPerm('Notifications', 'Alerts when inverter or plant data changes.', [Permission.notification]),
      ];

  /// True only when every permission for this platform is granted.
  static Future<bool> allGranted() async {
    try {
      if (_isMobile) {
        for (final p in list) {
          for (final h in p.handlers) {
            if (!(await h.status).isGranted) return false;
          }
        }
        return true;
      }
      // Web and desktop: location is the only runtime permission the browser or OS asks for.
      final loc = await Geolocator.checkPermission();
      return loc == LocationPermission.always || loc == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// Per-permission state for the gate screen: true when granted.
  static Future<List<bool>> statusList() async {
    final out = <bool>[];
    for (final p in list) {
      var ok = true;
      try {
        if (_isMobile) {
          for (final h in p.handlers) {
            if (!(await h.status).isGranted) ok = false;
          }
        } else if (p.isLocation) {
          final loc = await Geolocator.checkPermission();
          ok = loc == LocationPermission.always || loc == LocationPermission.whileInUse;
        }
      } catch (_) {
        ok = false;
      }
      out.add(ok);
    }
    return out;
  }

  /// Shows the system prompts one after another. Already-granted items are skipped.
  static Future<void> requestAll() async {
    try {
      if (_isMobile) {
        for (final p in list) {
          for (final h in p.handlers) {
            if (!(await h.status).isGranted) await h.request();
          }
        }
      } else {
        final loc = await Geolocator.checkPermission();
        if (loc == LocationPermission.denied) await Geolocator.requestPermission();
      }
    } catch (_) {}
  }

  /// True when at least one permission was refused for good and must be changed in system settings.
  static Future<bool> anyPermanentlyDenied() async {
    try {
      if (!_isMobile) {
        return (await Geolocator.checkPermission()) == LocationPermission.deniedForever;
      }
      for (final p in list) {
        for (final h in p.handlers) {
          final s = await h.status;
          if (s.isPermanentlyDenied) return true;
        }
      }
    } catch (_) {}
    return false;
  }

  static Future<void> openSettings() async {
    try {
      if (_isMobile) {
        await openAppSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }
}
