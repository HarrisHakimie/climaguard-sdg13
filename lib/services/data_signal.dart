import 'package:flutter/foundation.dart';

// Counter that screens listen to. The admin panel increases it after
// changing data, so other screens kept alive in the bottom navigation
// can reload their lists.
final ValueNotifier<int> appDataChanged = ValueNotifier<int>(0);

void notifyDataChanged() {
  appDataChanged.value++;
}
