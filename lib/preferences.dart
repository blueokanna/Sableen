import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'design.dart';
import 'device_access_settings.dart';

class Preferences extends ChangeNotifier {
  Preferences(this.disk);
  final SharedPreferencesAsync disk;
  String language = 'system';
  Glass glass = Glass.blur;
  Palette palette = Palette.dynamic;
  int columns = 2;
  static const playbackRates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  double playbackRate = 1;
  Future<void> _rateWrites = Future.value();
  bool allowSmallWindow = true;
  Future<void> restore() async {
    language = await disk.getString('language') ?? 'system';
    columns = await disk.getString('columns') == '1' ? 1 : 2;
    final rate = double.tryParse(await disk.getString('playbackRate') ?? '');
    playbackRate = playbackRates.contains(rate) ? rate! : 1;
    allowSmallWindow = await disk.getString('allowSmallWindow') != 'false';
    final g = await disk.getString('glass'),
        p = await disk.getString('palette');
    glass = Glass.values.where((v) => v.name == g).firstOrNull ?? Glass.blur;
    palette =
        Palette.values.where((v) => v.name == p).firstOrNull ?? Palette.dynamic;
  }

  Future<void> save(String key, String value) async {
    if (key == 'playbackRate') {
      final rate = double.tryParse(value);
      if (!playbackRates.contains(rate)) throw ArgumentError.value(value, key);
      playbackRate = rate!;
      notifyListeners();
      final write = _rateWrites.then((_) => disk.setString(key, value));
      _rateWrites = write.catchError((Object _) {});
      return write;
    }
    await disk.setString(key, value);
    switch (key) {
      case 'columns':
        columns = value == '1' ? 1 : 2;
      case 'allowSmallWindow':
        allowSmallWindow = value != 'false';
      case 'language':
        language = value;
      case 'glass':
        glass = Glass.values.byName(value);
      case 'palette':
        palette = Palette.values.byName(value);
    }
    notifyListeners();
  }
}

extension PreferenceAction on BuildContext {
  Future<void> choosePreference(
    Preferences preferences,
    String key,
    String value,
  ) async {
    try {
      await preferences.save(key, value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(this)
            .showSnackBar(SnackBar(content: Text(zh('设置保存失败', '設定儲存失敗'))));
      }
    }
  }
}

class Settings extends StatelessWidget {
  const Settings(this.preferences, {super.key, required this.bottomInset});

  final double bottomInset;
  final Preferences preferences;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: preferences,
    builder: (context, _) {
      Widget setting(
        IconData icon,
        String title,
        String key,
        String selected,
        Map<String, String> values,
      ) => ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(values[selected] ?? values.values.first),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () async {
          final choice = await showDialog<String>(
            context: context,
            animationStyle: TheaterMotion.panel(context),
            builder: (ctx) => SimpleDialog(
              title: Text(title),
              children: [
                for (final option in values.entries)
                  ListTile(
                    title: Text(option.value),
                    selected: selected == option.key,
                    trailing: selected == option.key
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.pop(ctx, option.key),
                  ),
              ],
            ),
          );
          if (choice != null && choice != selected && context.mounted) {
            selectionFeedback();
            await context.choosePreference(preferences, key, choice);
          }
        },
      );
      Widget section(String title, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 16, 12, 8),
            child: Text(
              title,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          ),
          Card.filled(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (index, row) in rows.indexed) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 56, endIndent: 16),
                  row,
                ],
              ],
            ),
          ),
        ],
      );
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(context.zh('设置', '設定')),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(24, 24, 24, bottomInset),
              children: [
                section(context.zh('浏览', '瀏覽'), [
                  setting(
                    Icons.dashboard_customize_outlined,
                    context.zh('剧场布局', '劇場佈局'),
                    'columns',
                    '${preferences.columns}',
                    {'1': '一列', '2': context.zh('两列', '兩列')},
                  ),
                  setting(
                    Icons.translate_rounded,
                    context.zh('界面语言', '介面語言'),
                    'language',
                    preferences.language,
                    {
                      'system': context.zh('跟随系统', '跟隨系統'),
                      'Hans': '简体中文',
                      'Hant': '繁體中文',
                    },
                  ),
                ]),
                section(context.zh('外观', '外觀'), [
                  setting(
                    Icons.palette_outlined,
                    context.zh('主题配色', '主題配色'),
                    'palette',
                    preferences.palette.name,
                    {
                      'dynamic': context.zh('系统动态色', '系統動態色'),
                      'monet': 'Monet',
                      'amoled': 'AMOLED Monet',
                    },
                  ),
                  setting(
                    Icons.layers_outlined,
                    context.zh('导航栏材质', '導覽列材質'),
                    'glass',
                    preferences.glass.name,
                    {
                      'solid': context.zh('原色', '原色'),
                      'blur': context.zh('高斯模糊', '高斯模糊'),
                      'liquid': 'Liquid Glass',
                      'aero': 'Aero Glass',
                    },
                  ),
                ]),
                if (hasDeviceAccessSettings)
                  section(context.zh('权限与功能', '權限與功能'), [
                    DeviceAccessSettings(
                      allowSmallWindow: preferences.allowSmallWindow,
                      onSmallWindowChanged: (enabled) =>
                          context.choosePreference(
                            preferences,
                            'allowSmallWindow',
                            enabled.toString(),
                          ),
                    ),
                  ]),
              ],
            ),
          ),
        ),
      );
    },
  );
}
