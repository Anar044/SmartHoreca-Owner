const _brandLetterGap = r'[\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]*';
final _legacyIntegrationName = RegExp(
  '[iıİｉ]$_brandLetterGap[iıİｉ]$_brandLetterGap[kｋ]$_brandLetterGap[oｏ]'
  r'(?:_[a-z0-9_]+|[ -]?(?:chain|front|office|cloud|rms|web))?|иико|айико|(?<![а-яё])айко(?![а-яё])',
  caseSensitive: false,
  unicode: true,
);

String ownerBrandText(String text) =>
    text.replaceAll(_legacyIntegrationName, 'Smart Horeca');

String ownerBrandErrorCode(String text) {
  final normalized = text.replaceAll(RegExp('iiko', caseSensitive: false), 'SH');
  return _legacyIntegrationName.hasMatch(normalized) ? 'MOBILE_ERROR' : normalized;
}

final _displayTextField = RegExp(
  r'^(?:answer|content|text|body|title|subtitle|label|message|error|reason|warning|notes?|comment|description|caption|name|source|provider)$|(?:Name|Title|Label|Message|Description|Comment|Warning|Reason|Note)$',
);
const _schemaParents = {'fields', 'columns', 'groups', 'measures', 'filters'};

/// Normalize text from upstream APIs and older cached snapshots at display time.
Map<String, dynamic> ownerBrandPayload(Map<String, dynamic> payload) =>
    _brandPayloadValue(payload, '', false) as Map<String, dynamic>;

Object? _brandPayloadValue(Object? value, String key, bool inSchema) {
  if (value is Map<String, dynamic>) {
    return value.map((field, item) => MapEntry(
      field, _brandPayloadValue(item, field, inSchema || _schemaParents.contains(field)),
    ));
  }
  if (value is List) {
    return value.map((item) => _brandPayloadValue(item, key, inSchema)).toList();
  }
  if (value is String && _displayTextField.hasMatch(key) &&
      !(inSchema && key == 'name')) {
    return ownerBrandText(value);
  }
  return value;
}
