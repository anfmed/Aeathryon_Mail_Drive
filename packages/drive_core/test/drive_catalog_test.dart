import 'package:drive_core/drive_core.dart';
import 'package:test/test.dart';

void main() {
  test('ids are unique and every entry carries a verification statement', () {
    expect(driveCatalog.map((e) => e.id).toSet().length, driveCatalog.length);
    expect(
      driveCatalog.every((e) => e.verification.isNotEmpty && e.name.isNotEmpty),
      isTrue,
    );
  });

  test('every WebDAV preset is https (or loopback) and passes the same safety rule as typed addresses', () {
    final presets = driveCatalog.where((e) => e.webdavUrl != null).toList();
    expect(presets.length, greaterThan(10));
    for (final e in presets) {
      expect(validatePresetUrl(e), isNull, reason: e.id);
    }
    expect(
      driveProviderById('stack')!.presetUrl('my name'),
      'https://my%20name.stackstorage.com/remote.php/webdav',
    );
    expect(
      driveProviderById('switchdrive')!.presetUrl('a'),
      'https://drive.switch.ch/remote.php/dav/files/a',
    );
    expect(
      driveProviderById('koofr')!.presetUrl('ignored'),
      'https://app.koofr.net/dav/Koofr',
    );
  });

  test('statuses are honest: planned/unavailable never pretend to connect; helper apps are desktop-only', () {
    for (final e in driveCatalog) {
      if (e.support == DriveSupport.planned ||
          e.support == DriveSupport.unavailable) {
        expect(e.canConnect, isFalse, reason: e.id);
        expect(e.note, isNotEmpty, reason: '${e.id} must say why');
      }
    }
    expect(driveProviderById('mega')!.desktopOnly, isTrue);
    expect(driveProviderById('mega')!.guide, contains('mega-webdav'));
    expect(driveProviderById('mega')!.guide, contains('127.0.0.1:4443'));
    expect(driveProviderById('dropbox')!.support, DriveSupport.experimental);
    expect(
      driveProviderById('icloud_drive')!.support,
      DriveSupport.unavailable,
    );
    expect(
      driveProviderById('google_drive')!.verified,
      isFalse,
    ); // blind-written: not claimed as verified
    expect(driveProviderById('yandex_disk')!.note, contains('22 June 2026'));
    expect(driveProviderById('pcloud_eu')!.note, contains('two-factor'));
  });

  test('the loopback addresses MEGAcmd/rclone print are accepted by the address rule', () {
    expect(
      normalizeWebDavUrl('http://127.0.0.1:4443/FR5QHCyJ/My-Folder', ''),
      'http://127.0.0.1:4443/FR5QHCyJ/My-Folder/',
    );
    expect(
      normalizeWebDavUrl('http://127.0.0.1:8080/', ''),
      'http://127.0.0.1:8080/',
    );
  });
}
