<?php
declare(strict_types=1);

/* Phone models by their marketing name: 'iPhone16,1' → 'iPhone 15 Pro', 'samsung SM-A546E' → 'Galaxy A54'. */

const IPHONES = [
    'iPhone8,1' => 'iPhone 6s', 'iPhone8,2' => 'iPhone 6s Plus', 'iPhone8,4' => 'iPhone SE',
    'iPhone9,1' => 'iPhone 7', 'iPhone9,3' => 'iPhone 7', 'iPhone9,2' => 'iPhone 7 Plus', 'iPhone9,4' => 'iPhone 7 Plus',
    'iPhone10,1' => 'iPhone 8', 'iPhone10,4' => 'iPhone 8', 'iPhone10,2' => 'iPhone 8 Plus', 'iPhone10,5' => 'iPhone 8 Plus',
    'iPhone10,3' => 'iPhone X', 'iPhone10,6' => 'iPhone X',
    'iPhone11,2' => 'iPhone XS', 'iPhone11,4' => 'iPhone XS Max', 'iPhone11,6' => 'iPhone XS Max', 'iPhone11,8' => 'iPhone XR',
    'iPhone12,1' => 'iPhone 11', 'iPhone12,3' => 'iPhone 11 Pro', 'iPhone12,5' => 'iPhone 11 Pro Max', 'iPhone12,8' => 'iPhone SE 2',
    'iPhone13,1' => 'iPhone 12 mini', 'iPhone13,2' => 'iPhone 12', 'iPhone13,3' => 'iPhone 12 Pro', 'iPhone13,4' => 'iPhone 12 Pro Max',
    'iPhone14,4' => 'iPhone 13 mini', 'iPhone14,5' => 'iPhone 13', 'iPhone14,2' => 'iPhone 13 Pro', 'iPhone14,3' => 'iPhone 13 Pro Max',
    'iPhone14,6' => 'iPhone SE 3', 'iPhone14,7' => 'iPhone 14', 'iPhone14,8' => 'iPhone 14 Plus',
    'iPhone15,2' => 'iPhone 14 Pro', 'iPhone15,3' => 'iPhone 14 Pro Max',
    'iPhone15,4' => 'iPhone 15', 'iPhone15,5' => 'iPhone 15 Plus', 'iPhone16,1' => 'iPhone 15 Pro', 'iPhone16,2' => 'iPhone 15 Pro Max',
    'iPhone17,3' => 'iPhone 16', 'iPhone17,4' => 'iPhone 16 Plus', 'iPhone17,1' => 'iPhone 16 Pro', 'iPhone17,2' => 'iPhone 16 Pro Max',
    'iPhone17,5' => 'iPhone 16e',
    'iPhone18,3' => 'iPhone 17', 'iPhone18,4' => 'iPhone Air', 'iPhone18,1' => 'iPhone 17 Pro', 'iPhone18,2' => 'iPhone 17 Pro Max',
];

/** Common Android phones in Iran: model-code prefix → name (region letters at the end are ignored). */
const ANDROIDS = [
    // Samsung Galaxy A / M / S / Z
    'SM-A055' => 'Galaxy A05', 'SM-A057' => 'Galaxy A05s', 'SM-A065' => 'Galaxy A06', 'SM-A105' => 'Galaxy A10', 'SM-A107' => 'Galaxy A10s',
    'SM-A125' => 'Galaxy A12', 'SM-A135' => 'Galaxy A13', 'SM-A137' => 'Galaxy A13', 'SM-A145' => 'Galaxy A14', 'SM-A146' => 'Galaxy A14 5G',
    'SM-A155' => 'Galaxy A15', 'SM-A156' => 'Galaxy A15 5G', 'SM-A165' => 'Galaxy A16', 'SM-A166' => 'Galaxy A16 5G', 'SM-A175' => 'Galaxy A17',
    'SM-A205' => 'Galaxy A20', 'SM-A207' => 'Galaxy A20s', 'SM-A217' => 'Galaxy A21s', 'SM-A225' => 'Galaxy A22', 'SM-A235' => 'Galaxy A23',
    'SM-A245' => 'Galaxy A24', 'SM-A255' => 'Galaxy A25', 'SM-A256' => 'Galaxy A25', 'SM-A265' => 'Galaxy A26', 'SM-A266' => 'Galaxy A26',
    'SM-A305' => 'Galaxy A30', 'SM-A307' => 'Galaxy A30s', 'SM-A315' => 'Galaxy A31', 'SM-A325' => 'Galaxy A32', 'SM-A336' => 'Galaxy A33',
    'SM-A346' => 'Galaxy A34', 'SM-A356' => 'Galaxy A35', 'SM-A366' => 'Galaxy A36', 'SM-A376' => 'Galaxy A37',
    'SM-A505' => 'Galaxy A50', 'SM-A507' => 'Galaxy A50s', 'SM-A515' => 'Galaxy A51', 'SM-A525' => 'Galaxy A52', 'SM-A526' => 'Galaxy A52 5G',
    'SM-A528' => 'Galaxy A52s', 'SM-A536' => 'Galaxy A53', 'SM-A546' => 'Galaxy A54', 'SM-A556' => 'Galaxy A55', 'SM-A566' => 'Galaxy A56',
    'SM-A576' => 'Galaxy A57', 'SM-A715' => 'Galaxy A71', 'SM-A725' => 'Galaxy A72', 'SM-A736' => 'Galaxy A73',
    'SM-M135' => 'Galaxy M13', 'SM-M146' => 'Galaxy M14', 'SM-M156' => 'Galaxy M15', 'SM-M236' => 'Galaxy M23', 'SM-M336' => 'Galaxy M33', 'SM-M346' => 'Galaxy M34', 'SM-M356' => 'Galaxy M35',
    'SM-G973' => 'Galaxy S10', 'SM-G975' => 'Galaxy S10+', 'SM-G970' => 'Galaxy S10e', 'SM-G980' => 'Galaxy S20', 'SM-G981' => 'Galaxy S20',
    'SM-G985' => 'Galaxy S20+', 'SM-G986' => 'Galaxy S20+', 'SM-G988' => 'Galaxy S20 Ultra', 'SM-G780' => 'Galaxy S20 FE', 'SM-G781' => 'Galaxy S20 FE',
    'SM-G990' => 'Galaxy S21 FE', 'SM-G991' => 'Galaxy S21', 'SM-G996' => 'Galaxy S21+', 'SM-G998' => 'Galaxy S21 Ultra',
    'SM-S901' => 'Galaxy S22', 'SM-S906' => 'Galaxy S22+', 'SM-S908' => 'Galaxy S22 Ultra', 'SM-S711' => 'Galaxy S23 FE',
    'SM-S911' => 'Galaxy S23', 'SM-S916' => 'Galaxy S23+', 'SM-S918' => 'Galaxy S23 Ultra', 'SM-S721' => 'Galaxy S24 FE',
    'SM-S921' => 'Galaxy S24', 'SM-S926' => 'Galaxy S24+', 'SM-S928' => 'Galaxy S24 Ultra', 'SM-S731' => 'Galaxy S25 FE',
    'SM-S931' => 'Galaxy S25', 'SM-S936' => 'Galaxy S25+', 'SM-S937' => 'Galaxy S25 Edge', 'SM-S938' => 'Galaxy S25 Ultra',
    'SM-S941' => 'Galaxy S26', 'SM-S946' => 'Galaxy S26+', 'SM-S948' => 'Galaxy S26 Ultra',
    'SM-N970' => 'Galaxy Note10', 'SM-N975' => 'Galaxy Note10+', 'SM-N980' => 'Galaxy Note20', 'SM-N981' => 'Galaxy Note20', 'SM-N985' => 'Galaxy Note20 Ultra', 'SM-N986' => 'Galaxy Note20 Ultra',
    'SM-F711' => 'Galaxy Z Flip3', 'SM-F721' => 'Galaxy Z Flip4', 'SM-F731' => 'Galaxy Z Flip5', 'SM-F741' => 'Galaxy Z Flip6', 'SM-F761' => 'Galaxy Z Flip7',
    'SM-F926' => 'Galaxy Z Fold3', 'SM-F936' => 'Galaxy Z Fold4', 'SM-F946' => 'Galaxy Z Fold5', 'SM-F956' => 'Galaxy Z Fold6', 'SM-F966' => 'Galaxy Z Fold7',
];

/** Xiaomi / Redmi / POCO and others usually report a readable name already; these fix the odd ones. */
const ANDROID_EXACT = [
    '2201117TG' => 'Redmi Note 11', '2201117TY' => 'Redmi Note 11', '2201116SG' => 'Redmi Note 11 Pro', '2201116TG' => 'Redmi Note 11 Pro',
    '21091116AG' => 'Redmi Note 11 Pro', '2209116AG' => 'Redmi Note 12 Pro', '23021RAAEG' => 'Redmi Note 12', '23021RAA2Y' => 'Redmi Note 12',
    '22111317G' => 'Redmi Note 12 Pro', '23129RAA4G' => 'Redmi Note 13', '23124RA7EO' => 'Redmi Note 13', '23117RA68G' => 'Redmi Note 13 Pro',
    '2312DRA50G' => 'Redmi Note 13 Pro', '23090RA98G' => 'Redmi Note 13 Pro+', '24117RN76G' => 'Redmi Note 14', '24116RNC1G' => 'Redmi Note 14 Pro',
    '2409BRN2CG' => 'Redmi Note 14 Pro 5G', '24090RA29G' => 'Redmi Note 14 Pro+',
    '220333QAG' => 'Redmi 10C', '22120RN86G' => 'Redmi 12C', '23053RN02A' => 'Redmi 12', '23108RN04Y' => 'Redmi 13C', '2404ARN45A' => 'Redmi 13',
    '22101320G' => 'POCO X5 Pro', '22111317PG' => 'POCO X5', '23122PCD1G' => 'POCO X6 Pro', '23122PCD1I' => 'POCO X6 Pro', '24095PCADG' => 'POCO X7 Pro',
    '2312FPCA6G' => 'POCO X6', '22021211RG' => 'POCO F4', '23049PCD8G' => 'POCO F5', '23013PC75G' => 'POCO F5 Pro', '24069PC21G' => 'POCO F6',
    '220333QPG' => 'POCO C40', '2207117BPG' => 'POCO M5', '22071219CG' => 'POCO M5s', '23128PC33I' => 'POCO M6',
    'M2101K6G' => 'Redmi Note 10 Pro', 'M2101K7AG' => 'Redmi Note 10', 'M2101K7BNY' => 'Redmi Note 10S', 'M2102J20SG' => 'POCO X3 Pro',
    'M2007J20CG' => 'POCO X3 NFC', 'M2003J15SC' => 'Redmi Note 9', 'M2003J6B2G' => 'Redmi Note 9 Pro', 'M2006C3LG' => 'Redmi 9A',
    '2107113SG' => 'Xiaomi 11T Pro', '21081111RG' => 'Xiaomi 11T', '2201123G' => 'Xiaomi 12', '2203121C' => 'Xiaomi 12 Pro',
    '23078PND5G' => 'Xiaomi 13T', '23088PND5R' => 'Xiaomi 13T Pro', '2306EPN60G' => 'Xiaomi 13T', '2407FPN8EG' => 'Xiaomi 14T Pro', '24072PX77G' => 'Xiaomi 14T',
];

function device_name(?string $platform, ?string $model): ?string
{
    $m = trim((string)$model);
    if ($m === '') return null;
    if (str_starts_with($m, 'iPhone') || str_starts_with($m, 'iPad')) {
        return IPHONES[$m] ?? (str_starts_with($m, 'iPad') ? 'iPad' : 'iPhone');
    }
    if ($m === 'Windows') return 'ویندوز';
    // 'samsung SM-A546E' → brand + code
    $parts = preg_split('/\s+/', $m, 2);
    $brand = count($parts) === 2 ? $parts[0] : '';
    $code = count($parts) === 2 ? $parts[1] : $m;
    if (isset(ANDROID_EXACT[$code])) return ANDROID_EXACT[$code];
    if (preg_match('/^SM-[A-Z]\d{3}/', $code, $mm)) {
        foreach (ANDROIDS as $k => $name) if (str_starts_with($mm[0], $k)) return $name;
    }
    if (preg_match('/^SM-[XTP]/', $code)) return 'Galaxy Tab';
    // most other brands already report a name ('Redmi Note 12', 'Pixel 8', 'POCO X6 Pro')
    $nice = ucfirst(strtolower($brand));
    if ($brand !== '' && !preg_match('/\d{4,}/', $code)) {
        return stripos($code, $brand) === 0 || preg_match('/^(Redmi|POCO|Pixel|Galaxy|Mi )/i', $code) ? $code : "$nice $code";
    }
    return $brand !== '' ? "$nice $code" : $code;
}
