import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/dashboard_model.dart';
import '../../data/repositories/profile_repository.dart';
import 'profile_event.dart';
import 'profile_state.dart';

class ProfileBloc extends Bloc<ProfileEvent, ProfileState> {
  final ProfileRepository repository;

  // Only the latest dashboard request may update the profile.
  int _profileRequestId = 0;

  // Upload and reset mutate the same avatar resource.
  bool _avatarOperationInProgress = false;

  // Account deletion is an exclusive lifecycle operation.
  bool _accountDeletionInProgress = false;

  // A deleted account is terminal for this ProfileBloc instance.
  bool _accountDeleted = false;

  bool get _profileOperationBlocked =>
      _avatarOperationInProgress ||
      _accountDeletionInProgress ||
      _accountDeleted;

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
    // Do not reload a profile during a mutation or after deletion.
    if (_profileOperationBlocked) return;

    final requestId = ++_profileRequestId;

    emit(ProfileLoading());

    try {
      final dashboard = await repository.getDashboard(locale: event.locale);

      // Ignore successful responses from superseded requests.
      if (requestId != _profileRequestId || emit.isDone) return;

      emit(ProfileLoaded(dashboard: dashboard));
    } catch (e) {
      // Ignore failures from superseded requests.
      if (requestId != _profileRequestId || emit.isDone) return;

      emit(ProfileError(message: e.toString()));
    }
  }

  Future<void> _onUpdateAvatar(
    UpdateAvatarRequested event,
    Emitter<ProfileState> emit,
  ) async {
    // Upload and reset cannot execute concurrently.
    if (_profileOperationBlocked) return;

    final currentDashboard = _extractDashboard(state);
    if (currentDashboard == null) return;

    _avatarOperationInProgress = true;

    // Prevent an older dashboard response from restoring the old avatar.
    _profileRequestId++;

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
    } finally {
      // Always release the shared avatar operation lock.
      _avatarOperationInProgress = false;
    }
  }

  Future<void> _onResetAvatar(
    ResetAvatarRequested event,
    Emitter<ProfileState> emit,
  ) async {
    // Upload and reset cannot execute concurrently.
    if (_profileOperationBlocked) return;

    final currentDashboard = _extractDashboard(state);
    if (currentDashboard == null) return;

    _avatarOperationInProgress = true;

    // Prevent an older dashboard response from restoring the old avatar.
    _profileRequestId++;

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
    } finally {
      // Always release the shared avatar operation lock.
      _avatarOperationInProgress = false;
    }
  }

  Future<void> _onDeleteAccount(
    DeleteAccountRequested event,
    Emitter<ProfileState> emit,
  ) async {
    // Prevent deletion during another mutation or after account deletion.
    if (_profileOperationBlocked) return;

    final currentDashboard = _extractDashboard(state);
    if (currentDashboard == null) return;

    _accountDeletionInProgress = true;

    // Invalidate all dashboard requests started before deletion.
    _profileRequestId++;

    emit(ProfileDeleting(dashboard: currentDashboard));
    try {
      await repository.deleteAccount();

      // No subsequent event may restore this deleted profile.
      _accountDeleted = true;
      _profileRequestId++;

      if (!emit.isDone) {
        emit(ProfileAccountDeleted());
      }
    } catch (e) {
      final cleanMessage = e.toString().replaceFirst('Exception: ', '');
      emit(ProfileDeleteError(
        dashboard: currentDashboard,
        message: cleanMessage,
      ));
    } finally {
      // Failure allows retry; success remains protected by _accountDeleted.
      _accountDeletionInProgress = false;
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
