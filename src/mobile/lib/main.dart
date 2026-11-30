import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'account/avatar_editor.dart';
import 'account/devices_screen.dart';
import 'account/security_models.dart';
import 'account/two_factor_screens.dart';
import 'api/api_client.dart';
import 'api/client_user_agent.dart';
import 'catalog/catalog_screens.dart';
import 'catalog/discovery_screens.dart';
import 'account/auth_layout.dart';
import 'catalog/history_screen.dart';
import 'errors/error_reporter.dart';
import 'settings/profile_widgets.dart';
import 'library/deep_link.dart';
import 'library/library_screens.dart';
import 'player/audio_handler.dart';
import 'player/mini_player.dart';
import 'player/player_controller.dart';
import 'player/player_screen.dart';
import 'settings/theme_controller.dart';
import 'shell/app_shell.dart';
import 'theme.dart';
import 'validation/auth_rules.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient()..userAgent = await clientUserAgent();
  final reporter = ErrorReporter(app: 'app', sink: api.reportClientError)..install();
  final handler = await createMusicAudioHandler();
  final player = PlayerController(api, handler: handler);
  try {
    await player.prepare();
  } catch (e) {
    debugPrint('audio session prepare failed: $e');
  }
  final themeController = await ThemeController.load();
  runApp(
    MusicAntiBlurApp(
      api: api,
      player: player,
      themeController: themeController,
      errorReporter: reporter,
    ),
  );
}

class MusicAntiBlurApp extends StatelessWidget {
  MusicAntiBlurApp({
    super.key,
    required this.api,
    this.player,
    ThemeController? themeController,
    ErrorReporter? errorReporter,
  }) : themeController = themeController ?? ThemeController() {
    errorReporter
      ?..messengerKey = _messengerKey
      ..route = () => _router.state.uri.path;
    player?.onLocalSessionRevoked = () {
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Доступ этого устройства отозван')),
      );
      _router.go('/login');
    };
  }

  final ApiClient api;
  final PlayerController? player;
  final ThemeController themeController;
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  late final GoRouter _router = GoRouter(
    initialLocation: '/login',
    // Ссылка на контент до входа: запоминаем и ведём на вход.
    // Синхронно для обычных маршрутов (первый кадр без ожидания); асинхронно только для ссылок.
    redirect: (_, state) {
      final link = routeForLink(state.uri);
      if (link == null) {
        return null;
      }
      return api.startupCheck().then((check) {
        if (check.status == SessionStatus.valid || check.status == SessionStatus.offline) {
          return null;
        }
        PendingLink.set(link);
        return '/login';
      });
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (_, _) => LoginScreen(api: api),
      ),
      GoRoute(
        path: '/register',
        builder: (_, _) => RegisterScreen(api: api),
      ),
      GoRoute(
        path: '/check-email',
        builder: (_, state) => CheckEmailScreen(
          api: api,
          email: state.uri.queryParameters['email'] ?? '',
        ),
      ),
      GoRoute(
        path: '/verify',
        builder: (_, _) => CodeScreen(
          api: api,
          title: 'Подтверждение почты',
          submitLabel: 'Подтвердить',
          onSubmit: (code, _) => api.verify(code),
          onDone: (context) {
            api.hasSession().then((ok) {
              if (!context.mounted) {
                return;
              }
              context.go(ok ? '/home' : '/login');
            });
          },
        ),
      ),
      GoRoute(
        path: '/forgot',
        builder: (_, _) => ForgotScreen(api: api),
      ),
      GoRoute(
        path: '/reset',
        builder: (_, _) => CodeScreen(
          api: api,
          title: 'Сброс пароля',
          submitLabel: 'Сменить пароль',
          requirePassword: true,
          onSubmit: (code, password) =>
              api.reset(code: code, newPassword: password ?? ''),
          onDone: (context) => context.go('/login'),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) {
          AppChrome.lastTab = shell.currentIndex;
          return AppChrome(
            index: shell.currentIndex,
            onSelect: (i) =>
                shell.goBranch(i, initialLocation: i == shell.currentIndex),
            child: shell,
          );
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (_, _) => HomeScreen(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/search',
                builder: (_, _) => SearchScreen(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (_, _) => LibraryScreen(api: api),
              ),
            ],
          ),
        ],
      ),
      // Профиль открывается поверх, только с аватара на Главной (без таб-бара).
      GoRoute(
        path: '/profile',
        builder: (_, _) =>
            SettingsScreen(api: api, themeController: themeController),
      ),
      GoRoute(path: '/settings', redirect: (_, _) => '/profile'),
      // Детальные экраны открываются поверх вкладок с той же рамкой (таб-бар и мини-плеер остаются).
      ShellRoute(
        builder: (context, _, child) => AppChrome(
          index: AppChrome.lastTab,
          onSelect: (i) => context.go(VizeTabBar.tabRoutes[i]),
          child: child,
        ),
        routes: [
          GoRoute(
            path: '/history',
            builder: (_, _) => HistoryScreen(api: api),
          ),
          GoRoute(
            path: '/artist/:id',
            builder: (_, state) =>
                ArtistScreen(api: api, id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/album/:id',
            builder: (_, state) =>
                AlbumScreen(api: api, id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/track/:id',
            builder: (_, state) =>
                TrackScreen(api: api, id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/devices',
            builder: (_, _) => DevicesScreen(api: api),
          ),
          GoRoute(
            path: '/security',
            builder: (_, _) => SecurityScreen(api: api),
          ),
          GoRoute(
            path: '/login-history',
            builder: (_, _) => LoginHistoryScreen(api: api),
          ),
          GoRoute(
            path: '/liked',
            builder: (_, _) => LikedPlaylistScreen(api: api),
          ),
          GoRoute(
            path: '/genre/:id',
            builder: (_, state) =>
                GenreScreen(api: api, id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/playlist/:id',
            builder: (_, state) =>
                PlaylistScreen(api: api, id: state.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/2fa',
        redirect: (_, state) =>
            state.extra is TwoFactorChallenge ? null : '/login',
        builder: (_, state) => TwoFactorLoginScreen(
          api: api,
          challenge: state.extra! as TwoFactorChallenge,
        ),
      ),
      // https-ссылка из превью: /s/{type}/{id} -> /{type}/{id}.
      GoRoute(
        path: '/s/:type/:id',
        redirect: (_, state) => routeForLink(state.uri) ?? '/home',
      ),
      if (player case final activePlayer?)
        GoRoute(
          path: '/player',
          builder: (_, _) => PlayerScreen(player: activePlayer),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final app = ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (_, mode, _) => MaterialApp.router(
        title: 'Music Anti Blur',
        theme: VizeTheme.light(),
        darkTheme: VizeTheme.dark(),
        themeMode: mode,
        routerConfig: _router,
        scaffoldMessengerKey: _messengerKey,
      ),
    );
    final current = player;
    if (current == null) {
      return app;
    }
    return PlayerScope(
      notifier: current,
      child: PlayerNoticeHost(
        player: current,
        messengerKey: _messengerKey,
        child: app,
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _password = TextEditingController();
  String _type = 'login';
  bool _busy = false;
  FormFeedback _feedback = FormFeedback.empty;
  bool _expired = false;

  @override
  void initState() {
    super.initState();
    widget.api
        .startupCheck()
        .then((check) {
          if (!mounted) return;
          if (check.status == SessionStatus.valid || check.status == SessionStatus.offline) {
            context.go(PendingLink.take() ?? '/home');
          } else if (widget.api.takeSessionExpiredNotice()) {
            setState(() => _expired = true);
          }
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _id.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Вход',
      showLogo: true,
      children: [
        if (_expired && _feedback.banner == null)
          const VizeFormBanner(message: 'Сессия истекла, войдите снова'),
        if (_feedback.banner != null)
          VizeFormBanner(message: _feedback.banner!),
        IdentifierTypeField(
          value: _type,
          onChanged: (v) => setState(() {
            _type = v;
            _feedback = FormFeedback.empty;
          }),
        ),
        const SizedBox(height: 16),
        VizeTextField(
          controller: _id,
          label: _type == 'email' ? 'Email' : 'Логин',
          keyboardType: _type == 'email'
              ? TextInputType.emailAddress
              : TextInputType.text,
          maxLength: _type == 'email' ? AuthRules.emailMax : AuthRules.loginMax,
          errorText: _feedback.of(['identifier', 'login', 'email']),
          autofillHints: _type == 'email'
              ? const [AutofillHints.email]
              : const [AutofillHints.username],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        const SizedBox(height: 12),
        VizePasswordField(
          controller: _password,
          label: 'Пароль',
          errorText: _feedback['password'],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: VizeLinkButton(
            label: 'Забыли пароль?',
            onPressed: () => context.push('/forgot'),
          ),
        ),
        const SizedBox(height: 12),
        VizePrimaryButton(
          label: 'Войти',
          busy: _busy,
          onPressed: () async {
            final codes = AuthRules.login(
              identifierType: _type,
              identifier: _id.text,
              password: _password.text,
            );
            if (codes.isNotEmpty) {
              setState(() => _feedback = FormFeedback.client(codes));
              return;
            }
            setState(() {
              _busy = true;
              _feedback = FormFeedback.empty;
            });
            try {
              final result = await widget.api.login(
                identifierType: _type,
                identifier: _id.text.trim(),
                password: _password.text,
              );
              if (!context.mounted) {
                return;
              }
              if (result is TwoFactorChallenge) {
                context.push('/2fa', extra: result);
                return;
              }
              unawaited(PlayerScope.maybeOf(context)?.restoreIfNeeded());
              context.go(PendingLink.take() ?? '/home');
            } catch (e) {
              if (mounted) {
                setState(() => _feedback = FormFeedback.fromError(e));
              }
            } finally {
              if (mounted) {
                setState(() => _busy = false);
              }
            }
          },
        ),
        const VizeOrDivider(),
        VizeSecondaryButton(
          label: 'Создать аккаунт',
          onPressed: () => context.push('/register'),
        ),
        const SizedBox(height: 16),
        Center(
          child: VizeLinkButton(
            label: 'У меня есть код подтверждения',
            onPressed: () => context.push('/verify'),
          ),
        ),
      ],
    );
  }
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _login = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  FormFeedback _feedback = FormFeedback.empty;

  @override
  void dispose() {
    _login.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Регистрация',
      children: [
        if (_feedback.banner != null)
          VizeFormBanner(message: _feedback.banner!),
        VizeTextField(
          controller: _login,
          label: 'Логин',
          maxLength: AuthRules.loginMax,
          errorText: _feedback['login'],
          autofillHints: const [AutofillHints.username],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        const SizedBox(height: 12),
        VizeTextField(
          controller: _email,
          label: 'Email',
          keyboardType: TextInputType.emailAddress,
          maxLength: AuthRules.emailMax,
          errorText: _feedback['email'],
          autofillHints: const [AutofillHints.email],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        const SizedBox(height: 12),
        VizePasswordField(
          controller: _password,
          label: 'Пароль (12–128 символов)',
          errorText: _feedback['password'],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        const SizedBox(height: 20),
        VizePrimaryButton(
          label: 'Зарегистрироваться',
          busy: _busy,
          onPressed: () async {
            final codes = AuthRules.register(
              login: _login.text,
              email: _email.text,
              password: _password.text,
            );
            if (codes.isNotEmpty) {
              setState(() => _feedback = FormFeedback.client(codes));
              return;
            }
            setState(() {
              _busy = true;
              _feedback = FormFeedback.empty;
            });
            try {
              await widget.api.register(
                login: _login.text.trim(),
                email: _email.text.trim(),
                password: _password.text,
              );
              if (!context.mounted) {
                return;
              }
              await context.push(
                '/check-email?email=${Uri.encodeComponent(_email.text.trim())}',
              );
            } catch (e) {
              if (mounted) {
                setState(() => _feedback = FormFeedback.fromError(e));
              }
            } finally {
              if (mounted) {
                setState(() => _busy = false);
              }
            }
          },
        ),
        const SizedBox(height: 16),
        Center(
          child: VizeLinkButton(
            label: 'Уже есть аккаунт? Войти',
            onPressed: () => popOrGo(context, '/login'),
          ),
        ),
      ],
    );
  }
}

class CheckEmailScreen extends StatefulWidget {
  const CheckEmailScreen({super.key, required this.api, required this.email});
  final ApiClient api;
  final String email;

  @override
  State<CheckEmailScreen> createState() => _CheckEmailScreenState();
}

class _CheckEmailScreenState extends State<CheckEmailScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  FormFeedback _feedback = FormFeedback.empty;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Проверьте почту',
      children: [
        Text(
          'Мы отправили 6-значный код на ${widget.email}.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        if (_feedback.banner != null)
          VizeFormBanner(message: _feedback.banner!),
        VizeCodeField(
          controller: _code,
          errorText: _feedback['code'],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        const SizedBox(height: 20),
        VizePrimaryButton(
          label: 'Подтвердить',
          busy: _busy,
          onPressed: () async {
            final codes = AuthRules.verify(_code.text);
            if (codes.isNotEmpty) {
              setState(() => _feedback = FormFeedback.client(codes));
              return;
            }
            setState(() {
              _busy = true;
              _feedback = FormFeedback.empty;
            });
            try {
              await widget.api.verify(_code.text.trim());
              if (!context.mounted) {
                return;
              }
              context.go(PendingLink.take() ?? '/home');
            } catch (e) {
              if (mounted) {
                setState(() => _feedback = FormFeedback.fromError(e));
              }
            } finally {
              if (mounted) {
                setState(() => _busy = false);
              }
            }
          },
        ),
        VizeLinkButton(
          onPressed: () async {
            try {
              await widget.api.resend(widget.email);
              if (context.mounted) {
                showVizeMessage(
                  context,
                  'Если аккаунт есть, письмо отправлено ещё раз.',
                );
              }
            } catch (e) {
              if (mounted) {
                setState(() => _feedback = FormFeedback.fromError(e));
              }
            }
          },
          label: 'Отправить ещё раз',
        ),
        VizeLinkButton(
          onPressed: () => popOrGo(context, '/login'),
          label: 'Ко входу',
        ),
      ],
    );
  }
}

class ForgotScreen extends StatefulWidget {
  const ForgotScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends State<ForgotScreen> {
  final _email = TextEditingController();
  bool _busy = false;
  FormFeedback _feedback = FormFeedback.empty;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Забыли пароль',
      children: [
        if (_feedback.banner != null)
          VizeFormBanner(message: _feedback.banner!),
        VizeTextField(
          controller: _email,
          label: 'Email',
          keyboardType: TextInputType.emailAddress,
          maxLength: AuthRules.emailMax,
          errorText: _feedback['email'],
          autofillHints: const [AutofillHints.email],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        const SizedBox(height: 20),
        VizePrimaryButton(
          label: 'Отправить код',
          busy: _busy,
          onPressed: () async {
            final codes = AuthRules.forgot(_email.text);
            if (codes.isNotEmpty) {
              setState(() => _feedback = FormFeedback.client(codes));
              return;
            }
            setState(() {
              _busy = true;
              _feedback = FormFeedback.empty;
            });
            try {
              await widget.api.forgot(_email.text.trim());
              if (context.mounted) {
                showVizeMessage(
                  context,
                  'Если email подтверждён, мы отправили код.',
                );
                context.push('/reset');
              }
            } catch (e) {
              if (mounted) {
                setState(() => _feedback = FormFeedback.fromError(e));
              }
            } finally {
              if (mounted) {
                setState(() => _busy = false);
              }
            }
          },
        ),
      ],
    );
  }
}

class CodeScreen extends StatefulWidget {
  const CodeScreen({
    super.key,
    required this.api,
    required this.title,
    required this.submitLabel,
    required this.onSubmit,
    required this.onDone,
    this.requirePassword = false,
  });

  final ApiClient api;
  final String title;
  final String submitLabel;
  final bool requirePassword;
  final Future<void> Function(String code, String? password) onSubmit;
  final void Function(BuildContext context) onDone;

  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  FormFeedback _feedback = FormFeedback.empty;

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: widget.title,
      children: [
        if (_feedback.banner != null)
          VizeFormBanner(message: _feedback.banner!),
        VizeCodeField(
          controller: _code,
          errorText: _feedback['code'],
          onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
        ),
        if (widget.requirePassword) ...[
          const SizedBox(height: 12),
          VizePasswordField(
            controller: _password,
            label: 'Новый пароль (12–128 символов)',
            errorText: _feedback.of(['newPassword', 'password']),
            onChanged: (_) => setState(() => _feedback = FormFeedback.empty),
          ),
        ],
        const SizedBox(height: 20),
        VizePrimaryButton(
          label: widget.submitLabel,
          busy: _busy,
          onPressed: () async {
            final codes = widget.requirePassword
                ? AuthRules.reset(code: _code.text, newPassword: _password.text)
                : AuthRules.verify(_code.text);
            if (codes.isNotEmpty) {
              setState(() => _feedback = FormFeedback.client(codes));
              return;
            }
            setState(() {
              _busy = true;
              _feedback = FormFeedback.empty;
            });
            try {
              await widget.onSubmit(
                _code.text.trim(),
                widget.requirePassword ? _password.text : null,
              );
              if (context.mounted) {
                widget.onDone(context);
              }
            } catch (e) {
              if (mounted) {
                setState(() => _feedback = FormFeedback.fromError(e));
              }
            } finally {
              if (mounted) {
                setState(() => _busy = false);
              }
            }
          },
        ),
      ],
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.api, this.themeController});
  final ApiClient api;
  final ThemeController? themeController;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _quality = 'auto';
  bool _loaded = false;
  StorageQuota? _quota;
  UserDto? _user;
  FormFeedback _feedback = FormFeedback.empty;

  static const _qualities = ['auto', 'aac_128', 'aac_256', 'src'];

  static String _qualityLabel(String code) => switch (code) {
    'auto' => 'Авто',
    'aac_128' => 'aac_128',
    'aac_256' => 'Высокое',
    'src' => 'Исходник',
    _ => code,
  };

  @override
  void initState() {
    super.initState();
    widget.api
        .settings()
        .then((s) {
          if (mounted) {
            setState(() {
              _quality = s.preferredQuality;
              _loaded = true;
            });
          }
        })
        .catchError((_) {
          if (mounted) {
            setState(() => _loaded = true);
          }
        });
    widget.api.currentUser.addListener(_onUserChanged);
    widget.api
        .ensureMe()
        .then((u) {
          if (mounted) {
            setState(() => _user = u);
          }
        })
        .catchError((_) {});
    widget.api
        .quota()
        .then((q) {
          if (mounted) {
            setState(() => _quota = q);
          }
        })
        .catchError((_) {});
  }

  void _onUserChanged() {
    final u = widget.api.currentUser.value;
    if (mounted && u != null) {
      setState(() => _user = u);
    }
  }

  @override
  void dispose() {
    widget.api.currentUser.removeListener(_onUserChanged);
    super.dispose();
  }

  String get _quotaLabel {
    final q = _quota;
    if (q == null) {
      return '…';
    }
    return '${StorageQuota.formatBytes(q.usedBytes)} из ${StorageQuota.formatBytes(q.maxBytes)}';
  }

  Future<void> _showQuota() async {
    final q = _quota;
    if (q == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.vize.bgElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Приватное хранилище',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Здесь лежат ваши копии треков, загруженные на сервер.',
                style: TextStyle(color: context.vize.accentMuted),
              ),
              const SizedBox(height: 16),
              Text(
                'Объём: $_quotaLabel',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: q.bytesRatio),
              const SizedBox(height: 16),
              Text(
                'Файлы: ${q.usedFiles} из ${q.maxFiles}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: q.filesRatio),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickQuality() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: context.vize.bgElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Качество звука',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              for (final q in _qualities)
                ListTile(
                  title: Text(
                    _qualityLabel(q),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  trailing: q == _quality
                      ? Icon(
                          Icons.check,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.pop(context, q),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || selected == _quality) {
      return;
    }
    try {
      final updated = await widget.api.updateSettings(selected);
      if (mounted) {
        setState(() => _quality = updated.preferredQuality);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _feedback = FormFeedback.fromError(e));
      }
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Выйти',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) {
      return;
    }
    await PlayerScope.maybeOf(context)?.resetLocal();
    await widget.api.logout();
    if (mounted) {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    return VizeScaffold(
      header: const VizeHeader(title: 'Профиль'),
      body: LayoutBuilder(
        builder: (context, box) {
          final side = ((box.maxWidth - 560) / 2).clamp(16.0, double.infinity);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 0, side, 24),
            children: [
              ProfileHeader(
                name: user?.login,
                email: user?.email,
                avatarUrl: user?.avatarUrl,
                avatarColor: user?.avatarColor,
                onAvatarTap: user == null ? null : () => showAvatarMenu(context, widget.api, user: user),
              ),
              const SizedBox(height: 24),
              if (_feedback.banner != null) ...[
                VizeFormBanner(message: _feedback.banner!),
                const SizedBox(height: 16),
              ],
              ProfileGroup(
                title: 'Аккаунт',
                rows: [
                  ProfileRow(
                    icon: Icons.devices_outlined,
                    label: 'Устройства',
                    value: 'Сессии',
                    onTap: () => context.push('/devices'),
                  ),
                  ProfileRow(
                    icon: Icons.shield_outlined,
                    label: 'Двухфакторная защита',
                    value: 'Вход',
                    onTap: () => context.push('/security'),
                  ),
                  ProfileRow(
                    icon: Icons.manage_history_outlined,
                    label: 'Журнал входов',
                    value: '90 дней',
                    onTap: () => context.push('/login-history'),
                  ),
                ],
              ),
              ProfileGroup(
                title: 'Воспроизведение',
                rows: [
                  ProfileRow(
                    icon: Icons.history,
                    label: 'История прослушивания',
                    onTap: () => context.push('/history'),
                  ),
                  ProfileRow(
                    icon: Icons.headphones_outlined,
                    label: 'Качество звука',
                    value: _loaded ? _qualityLabel(_quality) : '…',
                    onTap: _pickQuality,
                  ),
                ],
              ),
              ProfileGroup(
                title: 'Хранилище',
                rows: [
                  ProfileRow(
                    icon: Icons.cloud_outlined,
                    label: 'Квота',
                    value: _quotaLabel,
                    onTap: _showQuota,
                  ),
                ],
              ),
              if (widget.themeController case final controller?)
                ProfileGroup(
                  title: 'Оформление',
                  child: ThemeModeSelector(controller: controller),
                ),
              const SizedBox(height: 8),
              ProfileRow(
                icon: Icons.logout,
                label: 'Выйти',
                danger: true,
                onTap: _confirmLogout,
              ),
            ],
          );
        },
      ),
    );
  }
}
