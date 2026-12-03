import 'package:flutter/material.dart';

/// Identifiers for the 7 real-UI targets highlighted by Spentee's interactive tour.
enum AppTourTargetId {
  homeDashboard,
  addTransaction,
  budgets,
  analytics,
  spenteeAi,
  categories,
  profileSettings,
}

/// Static metadata for a single step in the 7-step interactive guided tour.
class AppTourStepSpec {
  final AppTourTargetId targetId;
  final int targetTabIndex;
  final IconData icon;
  final bool needsScrollEnsureVisible;

  const AppTourStepSpec({
    required this.targetId,
    required this.targetTabIndex,
    required this.icon,
    this.needsScrollEnsureVisible = false,
  });
}

/// Localized copy and step definitions for Spentee's 7-step interactive tour
/// across all 6 supported languages while preserving crisp dark fintech styling.
class AppTourStrings {
  static const List<AppTourStepSpec> steps = [
    AppTourStepSpec(
      targetId: AppTourTargetId.homeDashboard,
      targetTabIndex: 0,
      icon: Icons.account_balance_wallet_rounded,
      needsScrollEnsureVisible: true,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.addTransaction,
      targetTabIndex: 0,
      icon: Icons.add_circle_rounded,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.budgets,
      targetTabIndex: 4,
      icon: Icons.pie_chart_rounded,
      needsScrollEnsureVisible: true,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.analytics,
      targetTabIndex: 1,
      icon: Icons.bar_chart_rounded,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.spenteeAi,
      targetTabIndex: 3,
      icon: Icons.auto_awesome_rounded,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.categories,
      targetTabIndex: 4,
      icon: Icons.category_rounded,
      needsScrollEnsureVisible: true,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.profileSettings,
      targetTabIndex: 4,
      icon: Icons.settings_rounded,
    ),
  ];

  static String stepCounter(String lang, int currentOneBased, int total) {
    switch (lang) {
      case 'Hindi':
        return 'चरण $currentOneBased / $total';
      case 'Tamil':
        return 'படி $currentOneBased / $total';
      case 'Telugu':
        return 'దశ $currentOneBased / $total';
      case 'Kannada':
        return 'ಹಂತ $currentOneBased / $total';
      case 'Malayalam':
        return 'ഘട്ടം $currentOneBased / $total';
      default:
        return 'Step $currentOneBased of $total';
    }
  }

  static String backLabel(String lang) => _uiLabels[lang]?['back'] ?? 'Back';
  static String nextLabel(String lang) => _uiLabels[lang]?['next'] ?? 'Next';
  static String skipLabel(String lang) =>
      _uiLabels[lang]?['skip'] ?? 'Skip Tour';
  static String finishLabel(String lang) =>
      _uiLabels[lang]?['finish'] ?? 'Finish';

  static String replayTitle(String lang) =>
      _uiLabels[lang]?['replay_title'] ?? 'Replay App Tour';
  static String replaySubtitle(String lang) =>
      _uiLabels[lang]?['replay_sub'] ??
      'Take a quick guided walkthrough of Spentee';

  static String stepTitle(String lang, AppTourTargetId id) {
    final map = _stepCopy[lang] ?? _stepCopy['English']!;
    return map[id]?['title'] ?? _stepCopy['English']![id]!['title']!;
  }

  static String stepDescription(String lang, AppTourTargetId id) {
    final map = _stepCopy[lang] ?? _stepCopy['English']!;
    return map[id]?['body'] ?? _stepCopy['English']![id]!['body']!;
  }

  static const Map<String, Map<String, String>> _uiLabels = {
    'English': {
      'back': 'Back',
      'next': 'Next',
      'skip': 'Skip Tour',
      'finish': 'Finish',
      'replay_title': 'Replay App Tour',
      'replay_sub': 'Take a quick guided walkthrough of Spentee',
    },
    'Hindi': {
      'back': 'पीछे',
      'next': 'आगे',
      'skip': 'टूर छोड़ें',
      'finish': 'समाप्त',
      'replay_title': 'ऐप टूर फिर से देखें',
      'replay_sub': 'Spentee की मुख्य सुविधाओं का त्वरित परिचय देखें',
    },
    'Tamil': {
      'back': 'பின்',
      'next': 'அடுத்து',
      'skip': 'சுற்றுலாவை தவிர்',
      'finish': 'முடி',
      'replay_title': 'ஆப் சுற்றுலாவை மீண்டும் பார்',
      'replay_sub': 'Spentee-இன் முக்கிய அம்சங்களை விரைவாக அறிந்துகொள்ளுங்கள்',
    },
    'Telugu': {
      'back': 'వెనుకకు',
      'next': 'తర్వాత',
      'skip': 'టూర్ దాటవేయి',
      'finish': 'పూర్తి',
      'replay_title': 'యాప్ టూర్ మళ్లీ చూడండి',
      'replay_sub': 'Spentee ఫీచర్ల త్వరిత మార్గదర్శిని చూడండి',
    },
    'Kannada': {
      'back': 'ಹಿಂದೆ',
      'next': 'ಮುಂದೆ',
      'skip': 'ಟೂರ್ ಬಿಟ್ಟುಬಿಡಿ',
      'finish': 'ಮುಗಿಸು',
      'replay_title': 'ಆ್ಯಪ್ ಟೂರ್ ಮತ್ತೆ ನೋಡಿ',
      'replay_sub': 'Spentee ವೈಶಿಷ್ಟ್ಯಗಳ ತ್ವರಿತ ಮಾರ್ಗದರ್ಶಿ ಪಡೆಯಿರಿ',
    },
    'Malayalam': {
      'back': 'പിന്നിലേക്ക്',
      'next': 'അടുത്തത്',
      'skip': 'ടൂർ ഒഴിവാക്കുക',
      'finish': 'പൂർത്തിയാക്കുക',
      'replay_title': 'ആപ്പ് ടൂർ വീണ്ടും കാണുക',
      'replay_sub': 'Spentee-യിലെ പ്രധാന സവിശേഷതകൾ വേഗത്തിൽ പരിചയപ്പെടൂ',
    },
  };

  static const Map<String, Map<AppTourTargetId, Map<String, String>>>
      _stepCopy = {
    'English': {
      AppTourTargetId.homeDashboard: {
        'title': 'Your Home Dashboard',
        'body':
            'See your live available balance, monthly income, total spending, and daily expenses at a glance—plus hide balances or check your sync status anytime.',
      },
      AppTourTargetId.addTransaction: {
        'title': 'Add Transaction',
        'body':
            'Tap the + button anytime to manually record expenses, income, or transfers with categories and notes. Nothing is saved unless you choose to.',
      },
      AppTourTargetId.budgets: {
        'title': 'Monthly Budgets',
        'body':
            'Open Manage Budget here to set monthly spending limits by category, monitor real-time progress, and review month-end summaries without affecting your cash flow.',
      },
      AppTourTargetId.analytics: {
        'title': 'Analytics & Insights',
        'body':
            'Explore spending charts, category breakdowns, and multi-month financial trends right inside the Insights tab to spot where your money goes.',
      },
      AppTourTargetId.spenteeAi: {
        'title': 'Spentee AI Assistant',
        'body':
            'Chat with Spentee AI for personalized on-device spending insights, budget help, and money Q&A—messages are only sent when you ask.',
      },
      AppTourTargetId.categories: {
        'title': 'Custom Categories',
        'body':
            'Organize every transaction cleanly and create or edit custom income and expense categories here whenever your routine changes.',
      },
      AppTourTargetId.profileSettings: {
        'title': 'Profile & Settings',
        'body':
            'Manage your account, roast language preferences, reminders, AI data consent privacy controls, Help & Support—and replay this tour anytime.',
      },
    },
    'Hindi': {
      AppTourTargetId.homeDashboard: {
        'title': 'होम डैशबोर्ड',
        'body':
            'एक नज़र में अपना उपलब्ध बैलेंस, मासिक आय, कुल खर्च और आज का खर्च देखें—साथ ही बैलेंस छिपाएं या सिंक स्थिति जांचें।',
      },
      AppTourTargetId.addTransaction: {
        'title': 'लेनदेन जोड़ें',
        'body':
            'श्रेणी और नोट्स के साथ आय, खर्च या ट्रांसफर मैन्युअल रूप से दर्ज करने के लिए कभी भी + बटन पर टैप करें।',
      },
      AppTourTargetId.budgets: {
        'title': 'मासिक बजट',
        'body':
            'प्रत्येक श्रेणी के लिए मासिक सीमा तय करने, खर्च की प्रगति देखने और माह-अंत सारांश जांचने के लिए बजट प्रबंधन खोलें।',
      },
      AppTourTargetId.analytics: {
        'title': 'एनालिटिक्स और इनसाइट्स',
        'body':
            'इनसाइट्स टैब में खर्च चार्ट, श्रेणी विवरण और मासिक रुझान देखें ताकि समझ सकें आपका पैसा कहाँ जा रहा है।',
      },
      AppTourTargetId.spenteeAi: {
        'title': 'Spentee AI सहायक',
        'body':
            'व्यक्तिगत वित्तीय इनसाइट्स और सवाल-जवाब के लिए Spentee AI से चैट करें—आपकी अनुमति के बिना कोई संदेश नहीं भेजा जाता।',
      },
      AppTourTargetId.categories: {
        'title': 'कस्टम श्रेणियाँ',
        'body':
            'अपने खर्चों को बेहतर ढंग से व्यवस्थित करने के लिए यहाँ से कस्टम आय और व्यय श्रेणियाँ बनाएं या संपादित करें।',
      },
      AppTourTargetId.profileSettings: {
        'title': 'प्रोफ़ाइल और सेटिंग्स',
        'body':
            'यहाँ से भाषा, रिमाइंडर, खाता सेटिंग्स, AI डेटा सहमति, सहायता प्राप्त करें और कभी भी इस टूर को फिर से चलाएं।',
      },
    },
    'Tamil': {
      AppTourTargetId.homeDashboard: {
        'title': 'முகப்பு டாஷ்போர்டு',
        'body':
            'உங்கள் இருப்புத் தொகை, மாத வருமானம், மொத்தச் செலவு மற்றும் இன்றைய செலவுகளை ஒரே இடத்தில் உடனே பாருங்கள்.',
      },
      AppTourTargetId.addTransaction: {
        'title': 'பரிவர்த்தனை சேர்',
        'body':
            'வருமானம், செலவு அல்லது பரிமாற்றங்களைப் பதிவு செய்ய எப்போது வேண்டுமானாலும் + பொத்தானைத் தட்டவும்.',
      },
      AppTourTargetId.budgets: {
        'title': 'மாதாந்திர பட்ஜெட்',
        'body':
            'வகை வாரியான மாதாந்திர வரம்புகளை அமைக்கவும், செலவு முன்னேற்றத்தைக் கண்காணிக்கவும் இங்கே பட்ஜெட் நிர்வாகத்தைத் திறக்கவும்.',
      },
      AppTourTargetId.analytics: {
        'title': 'பகுப்பாய்வு மற்றும் நுண்ணறிவு',
        'body':
            'உங்கள் பணம் எங்கே செல்கிறது என்பதை அறிய Insights தாவலில் செலவு விளக்கப்படங்களையும் மாதப் போக்குகளையும் பாருங்கள்.',
      },
      AppTourTargetId.spenteeAi: {
        'title': 'Spentee AI உதவியாளர்',
        'body':
            'தனிப்பயனாக்கப்பட்ட நிதி நுண்ணறிவுகள் மற்றும் கேள்விகளுக்கு Spentee AI-உடன் உரையாடுங்கள்.',
      },
      AppTourTargetId.categories: {
        'title': 'தனிப்பயன் வகைகள்',
        'body':
            'உங்கள் செலவுகளை ஒழுங்குபடுத்த புதிய வருமானம் மற்றும் செலவு வகைகளை இங்கே உருவாக்கலாம் அல்லது திருத்தலாம்.',
      },
      AppTourTargetId.profileSettings: {
        'title': 'சுயவிவரம் & அமைப்புகள்',
        'body':
            'மொழி விருப்பம், நினைவூட்டல்கள், கணக்கு மற்றும் தனியுரிமை அமைப்புகள், உதவி மற்றும் இந்த சுற்றுலாவை மீண்டும் காணுதல் அனைத்தும் இங்கே.',
      },
    },
    'Telugu': {
      AppTourTargetId.homeDashboard: {
        'title': 'హోమ్ డ్యాష్‌బోర్డ్',
        'body':
            'మీ ప్రస్తుత బ్యాలెన్స్, నెలవారీ ఆదాయం, ఖర్చులు మరియు రోజువారీ వివరాలు ఒకే చోట సులభంగా చూడండి.',
      },
      AppTourTargetId.addTransaction: {
        'title': 'లావాదేవీని జోడించండి',
        'body':
            'ఆదాయం, ఖర్చు లేదా బదిలీలను మాన్యువల్‌గా నమోదు చేయడానికి ఎప్పుడైనా + బటన్‌ను నొక్కండి.',
      },
      AppTourTargetId.budgets: {
        'title': 'నెలవారీ బడ్జెట్లు',
        'body':
            'కేటగిరీ వారీగా నెలవారీ బడ్జెట్ పరిమితులను సెట్ చేసి ఖర్చు పురోగతిని ఇక్కడ ట్రాక్ చేయండి.',
      },
      AppTourTargetId.analytics: {
        'title': 'విశ్లేషణ & ఇన్‌సైట్స్',
        'body':
            'మీ ఖర్చు చార్ట్‌లు మరియు నెలవారీ ట్రెండ్‌లను చూడటానికి Insights ట్యాబ్‌ను ఉపయోగించండి.',
      },
      AppTourTargetId.spenteeAi: {
        'title': 'Spentee AI అసిస్టెంట్',
        'body':
            'వ్యక్తిగతీకరించిన ఆర్థిక విశ్లేషణలు మరియు ప్రశ్నల కోసం Spentee AIతో చాట్ చేయండి.',
      },
      AppTourTargetId.categories: {
        'title': 'కస్టమ్ కేటగిరీలు',
        'body':
            'మీ ఖర్చులను చక్కగా నిర్వహించడానికి ఇక్కడ కస్టమ్ ఆదాయం మరియు ఖర్చు కేటగిరీలను నిర్వహించండి.',
      },
      AppTourTargetId.profileSettings: {
        'title': 'ప్రొఫైల్ & సెట్టింగ్‌లు',
        'body':
            'భాష, రిమైండర్లు, ఖాతా వివరాలు, గోప్యతా నియంత్రణలు మరియు సహాయాన్ని ఇక్కడ నుండి నిర్వహించండి.',
      },
    },
    'Kannada': {
      AppTourTargetId.homeDashboard: {
        'title': 'ಹೋಮ್ ಡ್ಯಾಶ್‌ಬೋರ್ಡ್',
        'body':
            'ನಿಮ್ಮ ಲಭ್ಯವಿರುವ ಬ್ಯಾಲೆನ್ಸ್, ತಿಂಗಳ ಆದಾಯ, ಒಟ್ಟು ಖರ್ಚು ಮತ್ತು ದಿನದ ವೆಚ್ಚಗಳನ್ನು ಒಂದೇ ನೋಟದಲ್ಲಿ ಪರಿಶೀಲಿಸಿ.',
      },
      AppTourTargetId.addTransaction: {
        'title': 'ವಹಿವಾಟು ಸೇರಿಸಿ',
        'body':
            'ಆದಾಯ, ಖರ್ಚು ಅಥವಾ ವರ್ಗಾವಣೆಗಳನ್ನು ದಾಖಲಿಸಲು ಯಾವುದೇ ಸಮಯದಲ್ಲಿ + ಬಟನ್ ಟ್ಯಾಪ್ ಮಾಡಿ.',
      },
      AppTourTargetId.budgets: {
        'title': 'ತಿಂಗಳ ಬಜೆಟ್‌ಗಳು',
        'body':
            'ಪ್ರತಿ ವರ್ಗಕ್ಕೆ ತಿಂಗಳ ಖರ್ಚು ಮಿತಿಯನ್ನು ನಿಗದಿಪಡಿಸಲು ಮತ್ತು ಪ್ರಗತಿಯನ್ನು ನೋಡಲು ಇಲ್ಲಿ ಬಜೆಟ್ ನಿರ್ವಹಣೆಯನ್ನು ತೆರೆಯಿರಿ.',
      },
      AppTourTargetId.analytics: {
        'title': 'ವಿಶ್ಲೇಷಣೆ ಮತ್ತು ಒಳನೋಟಗಳು',
        'body':
            'ನಿಮ್ಮ ಹಣ ಎಲ್ಲಿ ಖರ್ಚಾಗುತ್ತಿದೆ ಎಂಬುದನ್ನು ತಿಳಿಯಲು Insights ಟ್ಯಾಬ್‌ನಲ್ಲಿ ಚಾರ್ಟ್‌ಗಳು ಮತ್ತು ಟ್ರೆಂಡ್‌ಗಳನ್ನು ನೋಡಿ.',
      },
      AppTourTargetId.spenteeAi: {
        'title': 'Spentee AI ಸಹಾಯಕ',
        'body':
            'ವೈಯಕ್ತಿಕಗೊಳಿಸಿದ ಹಣಕಾಸು ಸಲಹೆ ಮತ್ತು ಪ್ರಶ್ನೋತ್ತರಗಳಿಗಾಗಿ Spentee AI ಜೊತೆ ಚಾಟ್ ಮಾಡಿ.',
      },
      AppTourTargetId.categories: {
        'title': 'ಕಸ್ಟಮ್ ವರ್ಗಗಳು',
        'body':
            'ನಿಮ್ಮ ವಹಿವಾಟುಗಳನ್ನು ವ್ಯವಸ್ಥಿತವಾಗಿ ಇಡಲು ಇಲ್ಲಿ ಕಸ್ಟಮ್ ಆದಾಯ ಮತ್ತು ಖರ್ಚು ವರ್ಗಗಳನ್ನು ನಿರ್ವಹಿಸಿ.',
      },
      AppTourTargetId.profileSettings: {
        'title': 'ಪ್ರೊಫೈಲ್ ಮತ್ತು ಸೆಟ್ಟಿಂಗ್‌ಗಳು',
        'body':
            'ಭಾಷೆ, ಜ್ಞಾಪನೆಗಳು, ಖಾತೆ, ಗೌಪ್ಯತೆ ನಿಯಂತ್ರಣಗಳು ಮತ್ತು ಸಹಾಯಕ್ಕಾಗಿ ಇಲ್ಲಿ ಪ್ರವೇಶಿಸಿ.',
      },
    },
    'Malayalam': {
      AppTourTargetId.homeDashboard: {
        'title': 'ഹോം ഡാഷ്‌ബോർഡ്',
        'body':
            'നിങ്ങളുടെ ബാലൻസ്, പ്രതിമാസ വരുമാനം, ചെലവുകൾ, ഇന്നത്തെ ഇടപാടുകൾ എന്നിവ ഒറ്റനോട്ടത്തിൽ കാണുക.',
      },
      AppTourTargetId.addTransaction: {
        'title': 'ഇടപാട് ചേർക്കുക',
        'body':
            'വരുമാനം, ചെലവ്, ട്രാൻസ്ഫറുകൾ എന്നിവ രേഖപ്പെടുത്താൻ എപ്പോൾ വേണമെങ്കിലും + ബട്ടൺ ടാപ്പ് ചെയ്യുക.',
      },
      AppTourTargetId.budgets: {
        'title': 'പ്രതിമാസ ബജറ്റുകൾ',
        'body':
            'ഓരോ വിഭാഗത്തിനും പ്രതിമാസ ചെലവ് പരിധി നിശ്ചയിക്കാനും പുരോഗതി കാണാനും ഇവിടെ ബജറ്റ് മാനേജ്‌മെന്റ് തുറക്കുക.',
      },
      AppTourTargetId.analytics: {
        'title': 'അനലിറ്റിക്സും വിവരങ്ങളും',
        'body':
            'ചെലവ് ചാർട്ടുകളും പ്രതിമാസ പ്രവണതകളും കാണാൻ Insights ടാബ് പരിശോധിക്കുക.',
      },
      AppTourTargetId.spenteeAi: {
        'title': 'Spentee AI അസിസ്റ്റന്റ്',
        'body':
            'വ്യക്തിഗത സാമ്പത്തിക വിവരങ്ങൾക്കും ചോദ്യങ്ങൾക്കുമായി Spentee AI-യുമായി ചാറ്റ് ചെയ്യുക.',
      },
      AppTourTargetId.categories: {
        'title': 'കസ്റ്റം വിഭാഗങ്ങൾ',
        'body':
            'നിങ്ങളുടെ ചെലവുകൾ കൃത്യമായി ക്രമീകരിക്കാൻ ഇവിടെ കസ്റ്റം വിഭാഗങ്ങൾ നിർമ്മിക്കുകയോ മാറ്റുകയോ ചെയ്യാം.',
      },
      AppTourTargetId.profileSettings: {
        'title': 'പ്രൊഫൈലും ക്രമീകരണങ്ങളും',
        'body':
            'ഭാഷ, ഓർമ്മപ്പെടുത്തലുകൾ, അക്കൗണ്ട്, സ്വകാര്യത, സഹായം എന്നിവ ഇവിടെ നിന്നും നിയന്ത്രിക്കുക.',
      },
    },
  };
}
