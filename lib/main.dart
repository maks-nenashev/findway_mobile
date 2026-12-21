import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'injection_container.dart' as di;

// --- СТРАНИЦЫ (PAGES) ---
import 'package:findway_mobile/features/search/presentation/pages/search_page.dart';
import 'package:findway_mobile/features/auth/presentation/pages/login_page.dart';
import 'package:findway_mobile/features/profile/presentation/pages/profile_page.dart';
import 'package:findway_mobile/features/search/presentation/pages/post_card_page.dart';
import 'package:findway_mobile/features/search/presentation/pages/post_edit_page.dart';
import 'package:findway_mobile/features/chat/presentation/pages/chat_room_page.dart';

// --- БЛОКИ И СОБЫТИЯ (BLOCS & EVENTS) ---
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_bloc.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/notification_bloc.dart';

// Глобальный ключ навигатора для возврата на корневой маршрут при выходе из сессии
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Инициализация сервисов и инжектора зависимостей (GetIt)
  await di.init();
  
  runApp(const FindWayApp());
}

class FindWayApp extends StatelessWidget {
  const FindWayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        // --- ГЛОБАЛЬНЫЕ БЛОКИ ---
        BlocProvider<AuthBloc>.value(
          value: di.sl<AuthBloc>()..add(CheckAuthStatus()),
        ),
        BlocProvider<NotificationBloc>(
          create: (context) => di.sl<NotificationBloc>(),
        ),
      ],
      child: BlocListener<AuthBloc, AuthState>(
        listenWhen: (previous, current) =>
            previous is AuthAuthenticated && current is AuthInitial,
        listener: (context, state) {
          // Сворачиваем стек навигации до корневого home, где BlocBuilder покажет LoginPage
          rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
        },
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          debugShowCheckedModeBanner: false,
          title: 'FindWay',
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF00F2FF),
            fontFamily: 'Orbitron',
          ),

          // =====================================================================
          // 🔥 АВТОМАТИЧЕСКИЙ РЕАКТИВНЫЙ РОУТИНГ (PRODUCTION GUARD)
          // =====================================================================
          home: BlocBuilder<AuthBloc, AuthState>(
            builder: (context, state) {
              if (state is AuthAuthenticated) {
                return const SearchPage();
              }

              // LoginPage остаётся смонтированным и сохраняет BlocConsumer.
              return const LoginPage();
            },
          ),

          // --- ИМЕНОВАННЫЕ МАРШРУТЫ ---
          onGenerateRoute: (settings) {
            final String defaultLocale = di.sl<di.LocaleRepository>().getCachedLocale();

            switch (settings.name) {
              case '/login':
                return MaterialPageRoute(builder: (_) => const LoginPage());

              case '/':
                return MaterialPageRoute(builder: (_) => const SearchPage());

              // --- КАРТОЧКА ПОСТА ---
              case '/post_details':
                final args = settings.arguments as Map<String, dynamic>?;
                final postId = args?['id'] as int? ?? 0;
                final category = args?['category'] as String? ?? 'people';
                final locale = args?['locale'] as String? ?? defaultLocale;
                
                return MaterialPageRoute(
                  builder: (_) => BlocProvider<SearchBloc>(
                    create: (context) => di.sl<SearchBloc>()..add(LoadPostDetails(
                      id: postId,
                      category: category,
                      locale: locale, 
                    )),
                    child: const PostCardPage(), 
                  ),
                );

              // --- РЕДАКТИРОВАНИЕ ПОСТА ---
              case '/post_edit':
                final args = settings.arguments as Map<String, dynamic>;
                return MaterialPageRoute(
                  builder: (_) => BlocProvider<SearchBloc>.value(
                    value: args['bloc'] as SearchBloc, 
                    child: PostEditPage(
                      postId: args['postId'],
                      initialCategory: args['initialCategory'],
                      initialTitle: args['initialTitle'],
                      initialText: args['initialText'],
                      initialLocalId: args['initialLocalId'],
                      initialChoiceId: args['initialChoiceId'],
                      initialActionId: args['initialActionId'],
                      existingImages: args['existingImages'] as List<String>? ?? [],
                    ),
                  ),
                );

              // --- ЛИЧНЫЕ СООБЩЕНИЯ (ЧАТ) ---
              case '/chat':
                final args = settings.arguments as Map<String, dynamic>;
                return MaterialPageRoute(
                  builder: (_) => BlocProvider<ChatBloc>(
                    create: (context) => di.sl<ChatBloc>(), 
                    child: ChatRoomPage(
                      recipientId: args['recipientId'] as int,
                      recipientName: args['username'] as String,
                      avatarUrl: args['avatarUrl'] as String?,
                      currentLocale: args['currentLocale'] as String? ?? defaultLocale,
                    ),
                  ),
                );

              // --- ЛИЧНЫЙ КАБИНЕТ (ПРОФИЛЬ) ---
              case '/profile':
                final args = settings.arguments as Map<String, dynamic>?;
                final String activeLocale = args?['locale'] as String? ?? defaultLocale;

                return MaterialPageRoute(
                  builder: (_) => BlocProvider<ProfileBloc>(
                    create: (context) => di.sl<ProfileBloc>()
                      ..add(FetchProfileEvent(locale: activeLocale)), 
                    child: ProfilePage(currentLocale: activeLocale),
                  ),
                );

              default:
                return MaterialPageRoute(builder: (_) => const LoginPage());
            }
          },
        ),
      ),
    );
  }
}