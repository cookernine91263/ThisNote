import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

Future<T?> showActionSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: AppPalette.of(context).surface,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Motion.base,
            reverseDuration: Motion.fast,
          ),
    builder: (context) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.79,
        ),
        child: builder(context),
      ),
    ),
  );
}
