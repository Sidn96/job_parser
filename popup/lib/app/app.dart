import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/radar_repository.dart';
import '../features/jobs/bloc/jobs_bloc.dart';
import '../features/jobs/view/jobs_page.dart';
import '../features/settings/bloc/settings_bloc.dart';
import '../features/settings/view/settings_page.dart';
import 'routes.dart';
import 'strings.dart';
import 'theme.dart';

class JobRadarApp extends StatelessWidget {
  const JobRadarApp({
    super.key,
    required this.repository,
    this.initialRoute,
    this.themeMode = ThemeMode.system,
    this.clock,
  });

  final RadarRepository repository;

  /// Defaults to the URL hash (`#/settings` for the options page).
  final String? initialRoute;
  final ThemeMode themeMode;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    return RepositoryProvider.value(
      value: repository,
      child: MaterialApp(
        title: AppStrings.appTitle,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        initialRoute: initialRoute,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => switch (settings.name) {
            Routes.settings => BlocProvider(
                create: (_) =>
                    SettingsBloc(repository)..add(const SettingsStarted()),
                child: const SettingsPage(),
              ),
            _ => BlocProvider(
                create: (_) => JobsBloc(repository, clock: clock)
                  ..add(const JobsStarted()),
                child: const JobsPage(),
              ),
          },
        ),
      ),
    );
  }
}
