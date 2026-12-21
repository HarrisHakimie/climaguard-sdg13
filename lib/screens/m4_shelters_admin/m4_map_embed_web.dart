import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

final Set<String> _registeredViews = <String>{};

Widget buildShelterMapEmbed({
  required String viewType,
  required double lat,
  required double lng,
}) {
  if (!_registeredViews.contains(viewType)) {
    _registeredViews.add(viewType);
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      final iframe = web.document.createElement('iframe') as web.HTMLIFrameElement;
      final bboxLng = 0.012;
      final bboxLat = 0.008;
      iframe.src =
          'https://www.openstreetmap.org/export/embed.html?bbox=${lng - bboxLng},${lat - bboxLat},${lng + bboxLng},${lat + bboxLat}&layer=mapnik&marker=$lat,$lng';
      iframe.style.border = '0';
      iframe.style.width = '100%';
      iframe.style.height = '100%';
      return iframe;
    });
  }

  return HtmlElementView(viewType: viewType);
}