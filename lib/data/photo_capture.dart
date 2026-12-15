import 'dart:convert';

import 'package:image_picker/image_picker.dart';

import '../domain/inspection.dart';

/// What came back from trying to attach a photograph to an item.
class CaptureResult {
  const CaptureResult({this.photo, this.problem});

  /// Null when no picture was taken: the user backed out, or the camera
  /// refused. [problem] then says which, and the screen shows it - a failed
  /// capture never reads as an item with no evidence needed.
  final InspectionPhoto? photo;

  /// Why there is no photograph. Null when there is one.
  final String? problem;

  bool get cancelled => photo == null && problem == null;
}

/// The camera and the photo roll.
///
/// Subclass it in tests; the app holds one instance and the screens call
/// [capture] on it.
///
/// Photographs of a site, a machine or the people on it stay in the one local
/// document with the register. Nothing here uploads, and the id a photograph is
/// stored under carries no site, client or person - see the README.
class PhotoCapture {
  PhotoCapture({ImagePicker? picker, this.newPhotoId = _clockId})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  /// Makes the opaque id a photograph is stored under. Injectable so a test
  /// gets a stable one.
  final String Function() newPhotoId;

  static String _clockId() =>
      'p-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  /// The longest edge a stored photograph is scaled to, and the JPEG quality.
  ///
  /// The register is one document on the device and it holds the pictures, so
  /// they have to be small enough that a year of inspections still opens
  /// quickly. 1600 px shows a cracked bracket or a missing earth strap.
  static const double maxEdge = 1600;
  static const int jpegQuality = 70;

  Future<CaptureResult> capture({bool fromGallery = false}) async {
    final takenAt = DateTime.now();
    try {
      final file = await _picker.pickImage(
        source: fromGallery ? ImageSource.gallery : ImageSource.camera,
        maxWidth: maxEdge,
        maxHeight: maxEdge,
        imageQuality: jpegQuality,
      );
      if (file == null) return const CaptureResult();
      return CaptureResult(
        photo: InspectionPhoto(
          id: newPhotoId(),
          takenAt: takenAt,
          bytesBase64: base64Encode(await file.readAsBytes()),
        ),
      );
    } on Exception catch (e) {
      return CaptureResult(
        problem:
            'No photograph was taken: the camera could not be used on '
            'this device ($e).',
      );
    }
  }
}
