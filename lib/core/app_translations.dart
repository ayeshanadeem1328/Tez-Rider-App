import 'package:get/get.dart';
import 'translations/en.dart';
import 'translations/ur.dart';
import 'translations/de.dart';
import 'translations/phrases.dart';
import 'translations/ui_phrases.dart';

class AppTranslations extends Translations {
  @override
  Map<String, Map<String, String>> get keys => {
        'en_US': enTranslations,
        'ur_PK': {...urUiPhrases, ...urPhrases, ...urTranslations},
        'de_DE': {...deUiPhrases, ...dePhrases, ...deTranslations},
      };
}
