import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/dashboard_model.dart';
import '../../data/repositories/profile_repository.dart';
import 'profile_event.dart';
import 'profile_state.dart';

class ProfileBloc extends Bloc<ProfileEvent, ProfileState> {
  final ProfileRepository repository;

  ProfileBloc({required this.repository}) : super(ProfileInitial()) {
    on<FetchProfileEvent>(_onFetchProfile);
    on<UpdateAvatarRequested>(_onUpdateAvatar);
    on<ResetAvatarRequested>(_onResetAvatar);
    on<DeleteAccountRequested>(_onDeleteAccount);
  }

  Future<void> _onFetchProfile(
    FetchProfileEvent event,
    Emitter<ProfileState> emit,
  ) async {
    emit(ProfileLoading());
    try {
      final dashboard = await repository.getDashboard(locale: event.locale);
      emit(ProfileLoaded(dashboard: dashboard));
    } catch (e) {
      emit(ProfileError(message: e.toString()));
    }
  }

  Future<void> _onUpdateAvatar(
    UpdateAvatarRequested event,
    Emitter<ProfileState> emit,
  ) async {
    final currentDashboard = _extractDashboard(state);
    if (currentDashboard == null) return;

    emit(ProfileAvatarUpdating(dashboard: currentDashboard));
    try {
      final newAvatarUrl = await repository.uploadAvatar(event.filePath);
      final updatedDashboard = currentDashboard.copyWith(
        user: currentDashboard.user.copyWith(
          avatarUrl: newAvatarUrl,
          clearAvatarUrl: newAvatarUrl == null || newAvatarUrl.isEmpty,
        ),
      );
      emit(ProfileLoaded(dashboard: updatedDashboard));
    } catch (e) {
      final cleanMessage = e.toString().replaceFirst('Exception: ', '');
      emit(ProfileAvatarError(
        dashboard: currentDashboard,
        message: cleanMessage,
      ));
    }
  }

  Future<void> _onResetAvatar(
    ResetAvatarRequested event,
    Emitter<ProfileState> emit,
  ) async {
    final currentDashboard = _extractDashboard(state);
    if (currentDashboard == null) return;

    emit(ProfileAvatarUpdating(dashboard: currentDashboard));
    try {
      final defaultAvatarUrl = await repository.resetAvatar();
      final updatedDashboard = currentDashboard.copyWith(
        user: currentDashboard.user.copyWith(
          avatarUrl: defaultAvatarUrl,
          clearAvatarUrl: defaultAvatarUrl == null || defaultAvatarUrl.isEmpty,
        ),
      );
      emit(ProfileLoaded(dashboard: updatedDashboard));
    } catch (e) {
      final cleanMessage = e.toString().replaceFirst('Exception: ', '');
      emit(ProfileAvatarError(
        dashboard: currentDashboard,
        message: cleanMessage,
      ));
    }
  }

  Future<void> _onDeleteAccount(
    DeleteAccountRequested event,
    Emitter<ProfileState> emit,
  ) async {
    final currentDashboard = _extractDashboard(state);
    if (currentDashboard == null) return;

    emit(ProfileDeleting(dashboard: currentDashboard));
    try {
      await repository.deleteAccount();
      emit(ProfileAccountDeleted());
    } catch (e) {
      final cleanMessage = e.toString().replaceFirst('Exception: ', '');
      emit(ProfileDeleteError(
        dashboard: currentDashboard,
        message: cleanMessage,
      ));
    }
  }

  DashboardModel? _extractDashboard(ProfileState currentState) {
    if (currentState is ProfileLoaded) return currentState.dashboard;
    if (currentState is ProfileAvatarUpdating) return currentState.dashboard;
    if (currentState is ProfileAvatarError) return currentState.dashboard;
    if (currentState is ProfileDeleting) return currentState.dashboard;
    if (currentState is ProfileDeleteError) return currentState.dashboard;
    return null;
  }
}