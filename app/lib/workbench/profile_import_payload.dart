import 'profile_extension_state.dart';
import 'user_data_profile.dart';

typedef ProfileImportDraft = ({ProfileImportPayload payload, String source});

class ProfileImportPayload {
  const ProfileImportPayload({
    required this.name,
    required this.icon,
    required this.resources,
    required this.documents,
    required this.snippets,
    required this.uiState,
    required this.extensions,
    required this.unknownFields,
  });

  final String name;
  final String? icon;
  final Set<ProfileResource> resources;
  final Map<ProfileResource, String?> documents;
  final Map<String, String> snippets;
  final Map<String, Object?> uiState;
  final Map<String, ProfileExtensionSelection> extensions;
  final List<String> unknownFields;
}
