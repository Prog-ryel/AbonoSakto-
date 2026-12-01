import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppLanguage {
  english('English'),
  bisaya('Bisaya'),
  tagalog('Tagalog');

  const AppLanguage(this.label);

  final String label;
}

enum AppFontSize {
  small('Small', .9),
  medium('Medium', 1),
  large('Large', 1.15);

  const AppFontSize(this.label, this.scale);

  final String label;
  final double scale;
}

@immutable
class AppPreferences {
  const AppPreferences({
    this.language = AppLanguage.english,
    this.fontSize = AppFontSize.medium,
  });

  final AppLanguage language;
  final AppFontSize fontSize;

  AppPreferences copyWith({AppLanguage? language, AppFontSize? fontSize}) {
    return AppPreferences(
      language: language ?? this.language,
      fontSize: fontSize ?? this.fontSize,
    );
  }
}

abstract final class AppPreferencesStore {
  static const _languageKey = 'app_language';
  static const _fontSizeKey = 'app_font_size';

  static final ValueNotifier<AppPreferences> current = ValueNotifier(
    const AppPreferences(),
  );

  static Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    final languageName = preferences.getString(_languageKey);
    final fontSizeName = preferences.getString(_fontSizeKey);
    current.value = AppPreferences(
      language: AppLanguage.values.firstWhere(
        (language) => language.name == languageName,
        orElse: () => AppLanguage.english,
      ),
      fontSize: AppFontSize.values.firstWhere(
        (fontSize) => fontSize.name == fontSizeName,
        orElse: () => AppFontSize.medium,
      ),
    );
  }

  static Future<void> setLanguage(AppLanguage language) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(_languageKey, language.name);
    if (!saved) {
      throw Exception('Could not save the selected app language.');
    }
    current.value = current.value.copyWith(language: language);
  }

  static Future<void> setFontSize(AppFontSize fontSize) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(_fontSizeKey, fontSize.name);
    if (!saved) {
      throw Exception('Could not save the selected app font size.');
    }
    current.value = current.value.copyWith(fontSize: fontSize);
  }
}
