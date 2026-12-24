import 'package:modern_tech_erp/app/sync_settings.dart';

class FakeApiKeyStorage implements ApiKeyStorage {
  FakeApiKeyStorage([this.value]);

  String? value;
  Object? readError;
  Object? writeError;
  Object? deleteError;

  @override
  Future<String?> read() async {
    if (readError case final error?) throw error;
    return value;
  }

  @override
  Future<void> write(String value) async {
    if (writeError case final error?) throw error;
    this.value = value;
  }

  @override
  Future<void> delete() async {
    if (deleteError case final error?) throw error;
    value = null;
  }
}
