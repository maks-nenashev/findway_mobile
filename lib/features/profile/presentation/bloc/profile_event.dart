import 'package:equatable/equatable.dart';

abstract class ProfileEvent extends Equatable {
  const ProfileEvent();

  @override
  List<Object?> get props => [];
}

class FetchProfileEvent extends ProfileEvent {
  final String locale;

  const FetchProfileEvent({required this.locale});

  @override
  List<Object?> get props => [locale];
}

class UpdateAvatarRequested extends ProfileEvent {
  final String filePath;

  const UpdateAvatarRequested({required this.filePath});

  @override
  List<Object?> get props => [filePath];
}

class ResetAvatarRequested extends ProfileEvent {
  const ResetAvatarRequested();
}

class DeleteAccountRequested extends ProfileEvent {
  const DeleteAccountRequested();
}