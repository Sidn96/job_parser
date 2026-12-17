/// Pure Dart core for Job Radar: models, feed adapters, normalization,
/// dedupe, tokenizer, scoring and extractive summaries.
///
/// No Flutter and no `dart:html`: this library runs in the MV3 service
/// worker (compiled with `dart compile js`) and in the Flutter popup.
library;

export 'src/adapters/feed_adapter.dart'
    show FeedAdapter, FeedParseException, FeedParseResult;
export 'src/adapters/json_adapters.dart'
    show ArbeitnowAdapter, GenericJsonAdapter, RemoteOkAdapter, RemotiveAdapter;
export 'src/adapters/registry.dart' show AutoAdapter, adapterFor, parseFeed;
export 'src/adapters/xml_adapters.dart'
    show FeedEntry, RssAdapter, WeWorkRemotelyAdapter;
export 'src/dates.dart' show parseFeedDate;
export 'src/dedupe.dart' show DedupeIndex, dedupeJobs, fuzzyKey, jobIdForUrl;
export 'src/models/feed_source.dart' show FeedKind, FeedSource, defaultSources;
export 'src/models/job_item.dart' show JobItem;
export 'src/models/profile.dart'
    show LocationPreference, NegativeKeyword, Profile, SkillKeyword;
export 'src/models/scored_job.dart' show JobSummary, ScoredJob;
export 'src/normalize.dart'
    show
        canonicalizeUrl,
        cleanInline,
        normalizeWhitespace,
        fixMojibake,
        normalizeTags,
        stripHtml;
export 'src/scoring.dart' show Scorer, ScoringConfig, compareRanked;
export 'src/state/defaults.dart' show starterProfile;
export 'src/state/messages.dart'
    show WorkerCommand, WorkerRequest, WorkerResponse;
export 'src/models/salary.dart' show ExchangeRates, Salary, SalaryPeriod;
export 'src/salary_text.dart'
    show
        currencyCodes,
        displaySalary,
        formatAmount,
        formatSalary,
        parseSalaryText,
        salaryFromDescription;
export 'src/state/radar_store.dart' show Migration, RadarState, RadarStore;
export 'src/state/radar_state.dart'
    show CachedJob, RadarMeta, RadarSettings, SeenIds, SourceStatus;
export 'src/state/storage_port.dart' show KeyValueStore, Logger;
export 'src/state/storage_keys.dart' show StorageKeys, storageSchemaVersion;
export 'src/summary.dart'
    show maxSummaryChars, splitSentences, summarize, truncate;
export 'src/tokenizer.dart'
    show TokenizedText, maxNgram, phraseOf, stem, techTokens, tokenize;
