part of 'configuration_policy.dart';

typedef _CFRef = Pointer<Void>;

final _coreFoundation = DynamicLibrary.open(
  '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
);

_RawPolicy? _readMacPolicy(String domain, String name, String type) =>
    using((arena) {
      final createString = _coreFoundation.lookupFunction<
          _CFRef Function(_CFRef, Pointer<Utf8>, Uint32),
          _CFRef Function(
              _CFRef, Pointer<Utf8>, int)>('CFStringCreateWithCString');
      final release = _coreFoundation.lookupFunction<Void Function(_CFRef),
          void Function(_CFRef)>('CFRelease');
      const utf8Encoding = 0x08000100;
      final appId = createString(
          nullptr, domain.toNativeUtf8(allocator: arena), utf8Encoding);
      final key = createString(
          nullptr, name.toNativeUtf8(allocator: arena), utf8Encoding);
      try {
        if (appId == nullptr || key == nullptr) return null;
        final isForced = _coreFoundation.lookupFunction<
            Uint8 Function(_CFRef, _CFRef),
            int Function(_CFRef, _CFRef)>('CFPreferencesAppValueIsForced');
        if (isForced(key, appId) == 0) return null;

        final copyValue = _coreFoundation.lookupFunction<
            _CFRef Function(_CFRef, _CFRef),
            _CFRef Function(_CFRef, _CFRef)>('CFPreferencesCopyAppValue');
        final preference = copyValue(key, appId);
        if (preference == nullptr) return null;
        try {
          final getType = _coreFoundation.lookupFunction<
              UnsignedLong Function(_CFRef),
              int Function(_CFRef)>('CFGetTypeID');
          final typeId = _coreFoundation.lookupFunction<UnsignedLong Function(),
              int Function()>(switch (type) {
            'boolean' => 'CFBooleanGetTypeID',
            'number' => 'CFNumberGetTypeID',
            _ => 'CFStringGetTypeID',
          });
          if (getType(preference) != typeId()) return null;
          final value = switch (type) {
            'boolean' => _coreFoundation.lookupFunction<Uint8 Function(_CFRef),
                    int Function(_CFRef)>('CFBooleanGetValue')(preference) !=
                0,
            'number' => _readMacPolicyNumber(preference, arena),
            _ => _readMacPolicyString(preference, arena),
          };
          return value == null ? null : (location: domain, value: value);
        } finally {
          release(preference);
        }
      } finally {
        if (key != nullptr) release(key);
        if (appId != nullptr) release(appId);
      }
    });

num? _readMacPolicyNumber(_CFRef preference, Arena arena) {
  final getNumber = _coreFoundation.lookupFunction<
      Uint8 Function(_CFRef, IntPtr, Pointer<Double>),
      int Function(_CFRef, int, Pointer<Double>)>('CFNumberGetValue');
  const cfNumberDoubleType = 13;
  final number = arena<Double>();
  return getNumber(preference, cfNumberDoubleType, number) == 0
      ? null
      : number.value;
}

String? _readMacPolicyString(_CFRef preference, Arena arena) {
  final length = _coreFoundation.lookupFunction<IntPtr Function(_CFRef),
      int Function(_CFRef)>('CFStringGetLength')(preference);
  // UTF-8 requires at most three bytes per UTF-16 code unit.
  final capacity = length * 3 + 1;
  if (capacity > _maxPolicyBytes) return null;
  final buffer = arena<Uint8>(capacity).cast<Utf8>();
  final copyString = _coreFoundation.lookupFunction<
      Uint8 Function(_CFRef, Pointer<Utf8>, IntPtr, Uint32),
      int Function(_CFRef, Pointer<Utf8>, int, int)>('CFStringGetCString');
  const utf8Encoding = 0x08000100;
  return copyString(preference, buffer, capacity, utf8Encoding) == 0
      ? null
      : buffer.toDartString();
}
