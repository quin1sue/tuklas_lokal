/// App-owned categories returned by the backend.
///
/// The values mirror the backend enum. An unrecognized future value becomes `null` instead of
/// leaking provider vocabulary or crashing an older client.
enum AppCategory {
  food('food', 'Food'),
  cafes('cafes', 'Cafes'),
  nature('nature', 'Nature'),
  scenicSpots('scenic_spots', 'Scenic spots'),
  shopping('shopping', 'Shopping'),
  attractions('attractions', 'Attractions'),
  studySpots('study_spots', 'Study spots'),
  hangout('hangout', 'Hangout');

  const AppCategory(this.value, this.label);

  final String value;
  final String label;

  static AppCategory? fromJson(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is! String) {
      throw const FormatException('app_category must be a string or null.');
    }
    for (final category in AppCategory.values) {
      if (category.value == value) {
        return category;
      }
    }
    return null;
  }
}
