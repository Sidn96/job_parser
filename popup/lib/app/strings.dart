/// Every user-visible string in the popup and options page.
abstract final class AppStrings {
  static const appTitle = 'Job Radar';

  // Jobs page
  static const refresh = 'Refresh now';
  static const refreshing = 'Refreshing…';
  static const openSettings = 'Settings';
  static const searchHint = 'Search title or company';
  static const clearSearch = 'Clear search';
  static const showFilters = 'Show filters';
  static const hideFilters = 'Hide filters';
  static const minScore = 'Minimum score';
  static const remoteOnly = 'Remote only';
  static const hideApplied = 'Hide applied';
  static const savedOnly = 'Saved only';
  static const withSalary = 'With salary';
  static const badJobLink = 'This listing has no valid link to open.';
  static const sources = 'Sources';
  static const allSources = 'All';
  static const loadingJobs = 'Loading jobs';
  static const noJobsTitle = 'No matches yet';
  static const noJobsBody =
      'Jobs that match your skills appear here after the next fetch. '
      'Refresh now, or add skills in Settings.';
  static const noFilteredJobsTitle = 'Nothing matches these filters';
  static const clearFilters = 'Clear filters';
  static const loadFailedTitle = 'Could not read saved jobs';
  static const retry = 'Retry';
  static const neverUpdated = 'Not fetched yet';

  static String updatedAgo(String ago) => 'Updated $ago';
  static String jobCount(int shown, int total) =>
      shown == total ? '$total jobs' : '$shown of $total jobs';
  static String minScoreValue(int value) => '$value+';
  static String sourcesFailing(int count) =>
      count == 1 ? '1 source failed' : '$count sources failed';
  static String sourceError(String name, String error) => '$name: $error';
  static String refreshDone(int newJobs) => switch (newJobs) {
        0 => 'No new jobs',
        1 => '1 new job',
        _ => '$newJobs new jobs',
      };
  static String refreshPartial(int newJobs, List<String> failed) =>
      '${refreshDone(newJobs)} · failed: ${failed.join(', ')}';
  static String actionFailed(String error) => 'Something went wrong: $error';

  // Job card
  static const apply = 'Apply';
  static const applied = 'Applied';
  static const save = 'Save';
  static const unsave = 'Remove from saved';
  static const saved = 'Saved';
  static const dismiss = 'Dismiss';
  static const dismissed = 'Job dismissed';
  static const remote = 'Remote';
  static const onSite = 'On-site';
  static const newLabel = 'New';
  static const showMore = 'Show more';
  static const showLess = 'Show less';
  static const unknownCompany = 'Unknown company';
  static const dateUnknown = 'Date unknown';
  static String scoreLabel(String score) => 'Score $score';
  static String salaryOriginal(String original) => 'Listed as $original';
  static String salarySemantics(String salary) => 'Salary $salary';
  static String matchedSkills(List<String> skills) =>
      'Matches ${skills.join(', ')}';
  static String cardSemantics({
    required String title,
    required String company,
    required String score,
    required String posted,
    String? salary,
  }) =>
      '$title at $company, score $score, '
      '${salary == null ? '' : '${salarySemantics(salary)}, '}$posted';

  // Time
  static const justNow = 'just now';
  static String minutesAgo(int n) => '${n}m ago';
  static String hoursAgo(int n) => '${n}h ago';
  static String daysAgo(int n) => n == 1 ? '1 day ago' : '$n days ago';
  static String postedAgo(String ago) => 'Posted $ago';

  // Settings
  static const settingsTitle = 'Settings';
  static const back = 'Back';
  static const skillsSection = 'Skills';
  static const skillsHelp =
      'Weight 1–10. Title matches count ×3, tags ×2, description ×1.';
  static const skillHint = 'Add a skill, e.g. Flutter';
  static const weight = 'Weight';
  static const addSkill = 'Add skill';
  static const removeSkill = 'Remove skill';
  static const negativesSection = 'Avoid';
  static const negativesHelp =
      'Keywords that lower a job’s score by the penalty.';
  static const negativeHint = 'Add a keyword, e.g. PHP';
  static const penalty = 'Penalty';
  static const addNegative = 'Add keyword';
  static const removeNegative = 'Remove keyword';
  static const excludeInTitle = 'Hide jobs with these words in the title';
  static const synonymsSection = 'Synonyms';
  static const synonymsHelp = 'An alias counts as its canonical term.';
  static const aliasHint = 'Alias, e.g. k8s';
  static const canonicalHint = 'Means, e.g. kubernetes';
  static const addSynonym = 'Add synonym';
  static const removeSynonym = 'Remove synonym';
  static const preferencesSection = 'Preferences';
  static const thresholdLabel = 'Badge threshold';
  static const thresholdHelp = 'Unseen jobs at or above this score are counted '
      'on the toolbar badge.';
  static const intervalLabel = 'Check for new jobs every';
  static const preferRemote = 'Only remote jobs';
  static const preferredLocations = 'Preferred locations';
  static const preferredLocationsHint = 'Comma-separated, e.g. Europe, remote';
  static const sourcesSection = 'Sources';
  static const sourceUrlHint = 'RSS, Atom or JSON feed URL';
  static const addSource = 'Add source';
  static const removeSource = 'Remove source';
  static const builtIn = 'Built-in';
  static const neverFetched = 'Not fetched yet';
  static const profileSection = 'Profile';
  static const exportProfile = 'Export JSON';
  static const importProfile = 'Import JSON';
  static const importTitle = 'Import profile';
  static const importHint = 'Paste a profile exported from Job Radar';
  static const cancel = 'Cancel';
  static const import = 'Import';
  static const exported = 'Profile exported';
  static const imported = 'Profile imported';
  static const loadSettingsFailed = 'Could not read settings';

  static String intervalOption(int minutes) => switch (minutes) {
        < 60 => '$minutes min',
        60 => '1 hour',
        < 1440 => '${minutes ~/ 60} hours',
        _ => '1 day',
      };
  static String thresholdValue(int value) => '$value';
  static String sourceOk(String ago, int count) => 'OK $ago · $count jobs';
  static String sourceFailed(String error) => 'Failed: $error';
  static String disabledSource(String name) => '$name (off)';
  static String weightValue(int w) => '$w';
  static String penaltyValue(num p) => '−${p.round()}';
  static String synonymRow(String alias, String canonical) =>
      '$alias = $canonical';

  // Salary settings
  static const salarySection = 'Salary';
  static const salaryHelp = 'Converted with daily European Central Bank '
      'reference rates (frankfurter.dev). Converted amounts are approximate '
      'and keep the listing\'s period (per hour, month or year).';
  static const salaryCurrencyLabel = 'Show salaries in';
  static const originalCurrency = 'Original currency';
  static const ratesPending = 'Downloading exchange rates…';
  static const ratesMissing =
      'Exchange rates not downloaded yet; salaries show in their original '
      'currency until they are.';
  static String ratesInfo(String rate, String? date) =>
      date == null ? rate : '$rate · ECB rate of $date';
  static String currencyOption(String code, String name) => '$code · $name';
  static const currencyNames = {
    'INR': 'Indian rupee', 'USD': 'US dollar', 'EUR': 'Euro', //
    'GBP': 'British pound', 'AUD': 'Australian dollar',
    'BRL': 'Brazilian real',
    'CAD': 'Canadian dollar', 'CHF': 'Swiss franc', 'CNY': 'Chinese yuan',
    'CZK': 'Czech koruna', 'DKK': 'Danish krone', 'HKD': 'Hong Kong dollar',
    'HUF': 'Hungarian forint', 'IDR': 'Indonesian rupiah',
    'ILS': 'Israeli shekel', 'ISK': 'Icelandic króna', 'JPY': 'Japanese yen',
    'KRW': 'South Korean won', 'MXN': 'Mexican peso',
    'MYR': 'Malaysian ringgit', 'NOK': 'Norwegian krone',
    'NZD': 'New Zealand dollar', 'PHP': 'Philippine peso',
    'PLN': 'Polish złoty', 'RON': 'Romanian leu', 'SEK': 'Swedish krona',
    'SGD': 'Singapore dollar', 'THB': 'Thai baht', 'TRY': 'Turkish lira',
    'ZAR': 'South African rand',
  };

  // Validation
  static const emptyKeyword = 'Enter a keyword';
  static String duplicateKeyword(String k) => '“$k” is already in the list';
  static const invalidUrl = 'Enter an http(s) feed URL';
  static const duplicateSource = 'That feed is already added';
  static const permissionDenied =
      'Permission to read that site was not granted, so the source was not added';
  static const invalidProfile =
      'That isn’t a Job Radar profile (expected JSON with a "skills" list)';
  static const emptySynonym = 'Enter both an alias and what it means';
}
