import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

class AddressLocationException implements Exception {
  const AddressLocationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AddressLocationService {
  static final _plusCodePattern = RegExp(
    r'^[23456789CFGHJMPQRVWX]{2,8}\+[23456789CFGHJMPQRVWX]{2,3}$',
    caseSensitive: false,
  );

  static String cleanAddress(String address) {
    final parts = address
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty && !_plusCodePattern.hasMatch(part))
        .toList();
    return parts.toSet().join(', ');
  }

  static Future<String> getCurrentAddress() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const AddressLocationException(
        'Turn on your device location service and try again.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const AddressLocationException(
        'Location permission was denied. Allow location access to find your address.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const AddressLocationException(
        'Location permission is blocked. Allow it in your device app settings.',
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    final placemarks = await Geocoding().placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );
    if (placemarks.isEmpty) {
      throw const AddressLocationException(
        'Could not find an address for your current location. You can enter it manually.',
      );
    }

    final place = placemarks.first;
    final address =
        [
              place.name,
              place.street,
              place.subLocality,
              place.locality,
              place.subAdministrativeArea,
              place.administrativeArea,
              place.postalCode,
              place.country,
            ]
            .whereType<String>()
            .map((part) => part.trim())
            .where((part) => part.isNotEmpty)
            .join(', ');
    final readableAddress = cleanAddress(address);

    if (readableAddress.isEmpty) {
      throw const AddressLocationException(
        'Could not find a readable address for your current location. You can enter it manually.',
      );
    }
    return readableAddress;
  }
}
