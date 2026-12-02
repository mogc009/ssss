import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

const String kGeckoViewType = 'ibetoo/gecko_view';

/// The page of one Gecko tab, drawn by the native GeckoView (hybrid composition, so scrolling and
/// video stay smooth). It takes every touch inside it: the page scrolls and zooms by itself.
class GeckoView extends StatelessWidget {
  final String tabId;
  const GeckoView({super.key, required this.tabId});

  @override
  Widget build(BuildContext context) {
    return PlatformViewLink(
      viewType: kGeckoViewType,
      surfaceFactory: (context, controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
            Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
          },
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        );
      },
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: kGeckoViewType,
          layoutDirection: TextDirection.ltr,
          creationParams: <String, Object?>{'tabId': tabId},
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }
}
