import '../core/session.dart';
import '../data/repository.dart';
import 'record_inputs.dart';

/// ISO 3166-1 alpha-2 country list matching Core Perfex Next's `countries()`.
const Map<String, String> kBundledCountriesByCode = {
  'AF': 'Afghanistan',
  'AL': 'Albania',
  'DZ': 'Algeria',
  'AS': 'American Samoa',
  'AD': 'Andorra',
  'AO': 'Angola',
  'AI': 'Anguilla',
  'AQ': 'Antarctica',
  'AG': 'Antigua & Barbuda',
  'AR': 'Argentina',
  'AM': 'Armenia',
  'AW': 'Aruba',
  'AU': 'Australia',
  'AT': 'Austria',
  'AZ': 'Azerbaijan',
  'BS': 'Bahamas',
  'BH': 'Bahrain',
  'BD': 'Bangladesh',
  'BB': 'Barbados',
  'BY': 'Belarus',
  'BE': 'Belgium',
  'BZ': 'Belize',
  'BJ': 'Benin',
  'BM': 'Bermuda',
  'BT': 'Bhutan',
  'BO': 'Bolivia',
  'BA': 'Bosnia & Herzegovina',
  'BW': 'Botswana',
  'BV': 'Bouvet Island',
  'BR': 'Brazil',
  'IO': 'British Indian Ocean Territory',
  'VG': 'British Virgin Islands',
  'BN': 'Brunei',
  'BG': 'Bulgaria',
  'BF': 'Burkina Faso',
  'BI': 'Burundi',
  'KH': 'Cambodia',
  'CM': 'Cameroon',
  'CA': 'Canada',
  'CV': 'Cape Verde',
  'BQ': 'Caribbean Netherlands',
  'KY': 'Cayman Islands',
  'CF': 'Central African Republic',
  'TD': 'Chad',
  'CL': 'Chile',
  'CN': 'China',
  'CX': 'Christmas Island',
  'CC': 'Cocos (Keeling) Islands',
  'CO': 'Colombia',
  'KM': 'Comoros',
  'CG': 'Congo - Brazzaville',
  'CD': 'Congo - Kinshasa',
  'CK': 'Cook Islands',
  'CR': 'Costa Rica',
  'HR': 'Croatia',
  'CU': 'Cuba',
  'CW': 'Curaçao',
  'CY': 'Cyprus',
  'CZ': 'Czechia',
  'CI': 'Côte d’Ivoire',
  'DK': 'Denmark',
  'DJ': 'Djibouti',
  'DM': 'Dominica',
  'DO': 'Dominican Republic',
  'EC': 'Ecuador',
  'EG': 'Egypt',
  'SV': 'El Salvador',
  'GQ': 'Equatorial Guinea',
  'ER': 'Eritrea',
  'EE': 'Estonia',
  'SZ': 'Eswatini',
  'ET': 'Ethiopia',
  'FK': 'Falkland Islands',
  'FO': 'Faroe Islands',
  'FJ': 'Fiji',
  'FI': 'Finland',
  'FR': 'France',
  'GF': 'French Guiana',
  'PF': 'French Polynesia',
  'TF': 'French Southern and Antarctic Lands',
  'GA': 'Gabon',
  'GM': 'Gambia',
  'GE': 'Georgia',
  'DE': 'Germany',
  'GH': 'Ghana',
  'GI': 'Gibraltar',
  'GR': 'Greece',
  'GL': 'Greenland',
  'GD': 'Grenada',
  'GP': 'Guadeloupe',
  'GU': 'Guam',
  'GT': 'Guatemala',
  'GG': 'Guernsey',
  'GN': 'Guinea',
  'GW': 'Guinea-Bissau',
  'GY': 'Guyana',
  'HT': 'Haiti',
  'HM': 'Heard Island & McDonald Islands',
  'HN': 'Honduras',
  'HK': 'Hong Kong SAR China',
  'HU': 'Hungary',
  'IS': 'Iceland',
  'IN': 'India',
  'ID': 'Indonesia',
  'IR': 'Iran',
  'IQ': 'Iraq',
  'IE': 'Ireland',
  'IM': 'Isle of Man',
  'IL': 'Israel',
  'IT': 'Italy',
  'JM': 'Jamaica',
  'JP': 'Japan',
  'JE': 'Jersey',
  'JO': 'Jordan',
  'KZ': 'Kazakhstan',
  'KE': 'Kenya',
  'KI': 'Kiribati',
  'KW': 'Kuwait',
  'KG': 'Kyrgyzstan',
  'LA': 'Laos',
  'LV': 'Latvia',
  'LB': 'Lebanon',
  'LS': 'Lesotho',
  'LR': 'Liberia',
  'LY': 'Libya',
  'LI': 'Liechtenstein',
  'LT': 'Lithuania',
  'LU': 'Luxembourg',
  'MO': 'Macao SAR China',
  'MG': 'Madagascar',
  'MW': 'Malawi',
  'MY': 'Malaysia',
  'MV': 'Maldives',
  'ML': 'Mali',
  'MT': 'Malta',
  'MH': 'Marshall Islands',
  'MQ': 'Martinique',
  'MR': 'Mauritania',
  'MU': 'Mauritius',
  'YT': 'Mayotte',
  'MX': 'Mexico',
  'FM': 'Micronesia',
  'MD': 'Moldova',
  'MC': 'Monaco',
  'MN': 'Mongolia',
  'ME': 'Montenegro',
  'MS': 'Montserrat',
  'MA': 'Morocco',
  'MZ': 'Mozambique',
  'MM': 'Myanmar (Burma)',
  'NA': 'Namibia',
  'NR': 'Nauru',
  'NP': 'Nepal',
  'NL': 'Netherlands',
  'NC': 'New Caledonia',
  'NZ': 'New Zealand',
  'NI': 'Nicaragua',
  'NE': 'Niger',
  'NG': 'Nigeria',
  'NU': 'Niue',
  'NF': 'Norfolk Island',
  'KP': 'North Korea',
  'MK': 'North Macedonia',
  'MP': 'Northern Mariana Islands',
  'NO': 'Norway',
  'OM': 'Oman',
  'PK': 'Pakistan',
  'PW': 'Palau',
  'PS': 'Palestinian Territories',
  'PA': 'Panama',
  'PG': 'Papua New Guinea',
  'PY': 'Paraguay',
  'PE': 'Peru',
  'PH': 'Philippines',
  'PN': 'Pitcairn Islands',
  'PL': 'Poland',
  'PT': 'Portugal',
  'PR': 'Puerto Rico',
  'QA': 'Qatar',
  'RO': 'Romania',
  'RU': 'Russia',
  'RW': 'Rwanda',
  'RE': 'Réunion',
  'WS': 'Samoa',
  'SM': 'San Marino',
  'SA': 'Saudi Arabia',
  'SN': 'Senegal',
  'RS': 'Serbia',
  'SC': 'Seychelles',
  'SL': 'Sierra Leone',
  'SG': 'Singapore',
  'SX': 'Sint Maarten',
  'SK': 'Slovakia',
  'SI': 'Slovenia',
  'SB': 'Solomon Islands',
  'SO': 'Somalia',
  'ZA': 'South Africa',
  'GS': 'South Georgia & South Sandwich Islands',
  'KR': 'South Korea',
  'SS': 'South Sudan',
  'ES': 'Spain',
  'LK': 'Sri Lanka',
  'BL': 'St. Barthélemy',
  'SH': 'St. Helena, Ascension & Tristan da Cunha',
  'KN': 'St. Kitts & Nevis',
  'LC': 'St. Lucia',
  'MF': 'St. Martin',
  'PM': 'St. Pierre & Miquelon',
  'VC': 'St. Vincent & Grenadines',
  'SD': 'Sudan',
  'SR': 'Suriname',
  'SJ': 'Svalbard & Jan Mayen',
  'SE': 'Sweden',
  'CH': 'Switzerland',
  'SY': 'Syria',
  'ST': 'São Tomé & Príncipe',
  'TW': 'Taiwan',
  'TJ': 'Tajikistan',
  'TZ': 'Tanzania',
  'TH': 'Thailand',
  'TL': 'Timor-Leste',
  'TG': 'Togo',
  'TK': 'Tokelau',
  'TO': 'Tonga',
  'TT': 'Trinidad & Tobago',
  'TN': 'Tunisia',
  'TM': 'Turkmenistan',
  'TC': 'Turks & Caicos Islands',
  'TV': 'Tuvalu',
  'TR': 'Türkiye',
  'UM': 'U.S. Outlying Islands',
  'VI': 'U.S. Virgin Islands',
  'UG': 'Uganda',
  'UA': 'Ukraine',
  'AE': 'United Arab Emirates',
  'GB': 'United Kingdom',
  'US': 'United States',
  'UY': 'Uruguay',
  'UZ': 'Uzbekistan',
  'VU': 'Vanuatu',
  'VA': 'Vatican City',
  'VE': 'Venezuela',
  'VN': 'Vietnam',
  'WF': 'Wallis & Futuna',
  'EH': 'Western Sahara',
  'YE': 'Yemen',
  'ZM': 'Zambia',
  'ZW': 'Zimbabwe',
  'AX': 'Åland Islands',
};

/// Returns all bundled ISO 3166-1 countries formatted for [pickRecord].
List<Json> bundledCountryOptions() => [
  for (final entry in kBundledCountriesByCode.entries)
    {
      'value': entry.key,
      'code': entry.key,
      'label': entry.value,
      'name': entry.value,
    },
];

/// Normalizes remote or schema country payloads (`List`, `{data: [...]}`,
/// `{countries: [...]}`) into uniform option maps.
List<Json> normalizeCountryOptions(Object? raw) {
  Object? source = raw;
  if (raw is Map) {
    source = raw['countries'] ?? raw['data'] ?? raw['items'];
  }
  if (source is! List) return const [];
  final out = <Json>[];
  for (final item in source) {
    if (item is! Map) continue;
    final rawLabel =
        (item['localized'] ??
                item['label'] ??
                item['name'] ??
                item['short_name'])
            ?.toString()
            .trim() ??
        '';
    final rawCode =
        (item['value'] ??
                item['code'] ??
                item['iso2'] ??
                item['country_code'] ??
                item['id'])
            ?.toString()
            .trim() ??
        '';
    final value = rawCode.isNotEmpty
        ? rawCode
        : resolveCountryCode(rawLabel);
    final label = rawLabel.isNotEmpty
        ? rawLabel
        : (kBundledCountriesByCode[value.toUpperCase()] ?? value);
    if (value.isEmpty && label.isEmpty) continue;
    out.add({
      'value': value,
      'code': value,
      'label': label,
      'name': label,
      if (item['dial_code'] != null) 'dial_code': item['dial_code'],
    });
  }
  return out;
}

/// Resolves any country representation (ISO code, name, or option map) to the
/// canonical code/ID expected by the backend.
String resolveCountryCode(
  Object? raw, {
  Iterable<Map> serverOptions = const [],
}) {
  if (raw == null) return '';
  var candidate = '';
  if (raw is Map) {
    candidate =
        (raw['value'] ??
                raw['code'] ??
                raw['iso2'] ??
                raw['country_code'] ??
                raw['id'] ??
                raw['label'] ??
                raw['name'] ??
                raw['short_name'])
            ?.toString()
            .trim() ??
        '';
  } else {
    candidate = raw.toString().trim();
  }
  if (candidate.isEmpty) return '';
  final lower = candidate.toLowerCase();
  final upper = candidate.toUpperCase();

  for (final opt in serverOptions) {
    final optCode =
        (opt['value'] ?? opt['code'] ?? opt['iso2'] ?? opt['id'])
            ?.toString()
            .trim();
    final optLabel =
        (opt['localized'] ?? opt['label'] ?? opt['name'] ?? opt['short_name'])
            ?.toString()
            .trim();
    if (optCode != null && optCode.isNotEmpty) {
      if (optCode.toLowerCase() == lower ||
          (optLabel != null && optLabel.toLowerCase() == lower)) {
        return optCode;
      }
    }
  }

  if (kBundledCountriesByCode.containsKey(upper)) return upper;
  for (final entry in kBundledCountriesByCode.entries) {
    if (entry.value.toLowerCase() == lower) return entry.key;
  }
  return candidate;
}

/// Resolves any country code, name, or option map to its human-readable label.
String resolveCountryLabel(
  Object? raw, {
  Iterable<Map> serverOptions = const [],
}) {
  if (raw is Map) {
    final localized =
        (raw['localized'] ?? raw['label'] ?? raw['name'] ?? raw['short_name'])
            ?.toString()
            .trim();
    if (localized != null && localized.isNotEmpty) return localized;
  }
  final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
  if (key.isEmpty) return '';
  final lower = key.toLowerCase();
  for (final opt in serverOptions) {
    final optCode =
        (opt['value'] ?? opt['code'] ?? opt['iso2'] ?? opt['id'])
            ?.toString()
            .trim();
    final optLabel =
        (opt['localized'] ?? opt['label'] ?? opt['name'] ?? opt['short_name'])
            ?.toString()
            .trim();
    if (optCode != null &&
        optCode.toLowerCase() == lower &&
        optLabel != null &&
        optLabel.isNotEmpty) {
      return optLabel;
    }
  }
  return kBundledCountriesByCode[key.toUpperCase()] ?? key;
}

/// Loads and filters countries from [preloaded] options, then
/// `flutter/v1/contact-options/countries`, falling back cleanly to
/// [bundledCountryOptions] if remote fetching fails or returns empty.
Future<List<Json>> searchCountryOptions({
  CrmRepository? api,
  String query = '',
  Iterable<Map> preloaded = const [],
  bool tryRemote = true,
}) async {
  final needle = query.trim().toLowerCase();
  bool matches(Json item) {
    if (needle.isEmpty) return true;
    final values = [
      item['label'],
      item['name'],
      item['value'],
      item['code'],
      item['dial_code'],
    ];
    return values.any(
      (v) => v != null && v.toString().toLowerCase().contains(needle),
    );
  }

  var candidates = normalizeCountryOptions(preloaded.toList());
  if (candidates.isEmpty && tryRemote && api != null) {
    try {
      final res = await api
          .watch(
            'flutter/v1/contact-options/countries',
            query: {if (query.trim().isNotEmpty) 'search': query.trim()},
          )
          .last;
      candidates = normalizeCountryOptions(res);
    } catch (_) {
      // Fall back to the bundled ISO country list below.
    }
  }
  if (candidates.isEmpty) {
    candidates = bundledCountryOptions();
  }
  return candidates.where(matches).toList();
}
