import 'progress_photo.dart';

class ProgressPhotoComparisonValidationException implements Exception {
  const ProgressPhotoComparisonValidationException(this.reason);

  final String reason;
}

/// A pair of photos from one owner, ordered by their date-only capture values.
final class ProgressPhotoComparison {
  ProgressPhotoComparison({required this.earlier, required this.later})
    : elapsedCalendarDays = progressPhotoElapsedCalendarDays(
        earlier.captureDate,
        later.captureDate,
      ) {
    if (earlier.id == later.id) {
      throw const ProgressPhotoComparisonValidationException('same_photo');
    }
    if (earlier.ownerUserId != later.ownerUserId) {
      throw const ProgressPhotoComparisonValidationException('owner');
    }
    if (elapsedCalendarDays <= 0) {
      throw const ProgressPhotoComparisonValidationException('chronology');
    }
  }

  final ProgressPhoto earlier;
  final ProgressPhoto later;
  final int elapsedCalendarDays;
}

int progressPhotoElapsedCalendarDays(DateTime earlier, DateTime later) {
  final earlierDay = DateTime.utc(earlier.year, earlier.month, earlier.day);
  final laterDay = DateTime.utc(later.year, later.month, later.day);
  return laterDay.difference(earlierDay).inDays;
}

List<ProgressPhoto> chronologicalProgressPhotos(
  Iterable<ProgressPhoto> photos,
) {
  final result = photos.toList()
    ..sort((a, b) {
      final byDate = a.captureDate.compareTo(b.captureDate);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
  return List.unmodifiable(result);
}
