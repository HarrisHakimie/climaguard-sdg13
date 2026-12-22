import 'package:flutter/material.dart';

Widget buildShelterMapEmbed({
  required String viewType,
  required double lat,
  required double lng,
}) {
  return Center(
    child: Text(
      'Map embed preview (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})',
    ),
  );
}