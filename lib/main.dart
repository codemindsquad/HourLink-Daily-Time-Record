import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'app.dart';
import 'core/providers.dart';
import 'core/repository.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  try {
    final config = jsonDecode(
      await rootBundle.loadString('config/supabase.json'),
    ) as Map<String, dynamic>;
    const urlOverride = String.fromEnvironment('SUPABASE_URL');
    const keyOverride = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    final url = urlOverride.isNotEmpty
        ? urlOverride
        : config['SUPABASE_URL'] as String;
    final key = keyOverride.isNotEmpty
        ? keyOverride
        : config['SUPABASE_PUBLISHABLE_KEY'] as String;
    await Supabase.initialize(
      url: url,
      publishableKey: key,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
    runApp(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            HourLinkRepository(
              Supabase.instance.client,
              url: url,
              publishableKey: key,
            ),
          ),
        ],
        child: const HourLinkApp(),
      ),
    );
  } catch (_) {
    runApp(
      MaterialApp(
        theme: hourLinkTheme(),
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'HourLink couldn’t start. Please close the app and try again.',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
