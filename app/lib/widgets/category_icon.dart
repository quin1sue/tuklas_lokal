import 'package:flutter/material.dart';

import '../models/app_category.dart';

/// Icon used for an app-owned category. Shared by Discover result cards and Place Details so the
/// same category always looks the same. Returns a generic place icon when the backend supplies no
/// mapped category.
IconData categoryIcon(AppCategory? category) {
  switch (category) {
    case AppCategory.food:
      return Icons.restaurant_outlined;
    case AppCategory.cafes:
      return Icons.local_cafe_outlined;
    case AppCategory.nature:
      return Icons.forest_outlined;
    case AppCategory.scenicSpots:
      return Icons.photo_camera_outlined;
    case AppCategory.shopping:
      return Icons.shopping_bag_outlined;
    case AppCategory.attractions:
      return Icons.attractions_outlined;
    case AppCategory.studySpots:
      return Icons.menu_book_outlined;
    case AppCategory.hangout:
      return Icons.groups_outlined;
    case null:
      return Icons.place_outlined;
  }
}
