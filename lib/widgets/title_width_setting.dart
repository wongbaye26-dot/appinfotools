import 'package:apk_info_tool/gen/strings.g.dart';
import 'package:apk_info_tool/providers/ui_config_provider.dart';
import 'package:apk_info_tool/widgets/title_value_layout.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CurrentTitleWidth extends Notifier<double> {
  @override
  double build() {
    return ref.read(uiConfigStateProvider.select((value) => value.titleWidth));
  }

  void setWidth(double value) {
    state = value;
  }
}

final currentTitleWidthProvider =
    NotifierProvider<CurrentTitleWidth, double>(CurrentTitleWidth.new);

class TitleWidthSetting extends ConsumerStatefulWidget {
  const TitleWidthSetting({super.key, this.showLabel = true});

  /// 卡片标题已经写了「标题宽度」时，行内标签就不必重复一遍。
  final bool showLabel;

  @override
  ConsumerState<TitleWidthSetting> createState() => _TitleWidthSettingState();
}

class _TitleWidthSettingState extends ConsumerState<TitleWidthSetting> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    double currentWidth = ref.watch(currentTitleWidthProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 滑块
        Row(
          children: [
            if (widget.showLabel) Text(t.settings.title_width),
            Expanded(
              child: Slider(
                value: currentWidth,
                min: kMinDetailTitleWidth,
                max: kMaxDetailTitleWidth,
                divisions: 24,
                label: currentWidth.round().toString(),
                onChanged: (value) {
                  ref.read(currentTitleWidthProvider.notifier).setWidth(value);
                },
                onChangeEnd: (value) {
                  ref
                      .read(uiConfigStateProvider.notifier)
                      .updateTitleWidth(value);
                },
              ),
            ),
            SizedBox(
              width: 50,
              child: Text('${currentWidth.round()}'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // 预览
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.settings.title_width_preview,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      alignment: Alignment.centerLeft,
                      width: currentWidth.clamp(
                        kMinDetailTitleWidth,
                        kMaxDetailTitleWidth,
                      ),
                      child: Text(
                        'Title',
                        // 与真实卡片同一个样式函数 —— 预览不能是另一套字体。
                        style: detailTitleStyle(context),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: SelectableText(t.settings.title_width_sample),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
