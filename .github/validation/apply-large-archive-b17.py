from pathlib import Path
root=Path("ios/Sources")
def edit(p,old,new):
    s=p.read_text()
    assert s.count(old)==1,(str(p),old[:100],s.count(old))
    p.write_text(s.replace(old,new,1))
p=root/"LocalSigning.swift"
edit(p,'    case archive = "local-sign-invalid-archive"','''    case archive = "local-sign-invalid-archive"
    case expandedLimit = "local-sign-expanded-limit"
    case insufficientSpace = "local-sign-insufficient-space"''')
edit(p,'    private static let maximumExpandedBytes: UInt64 = 1024 * 1024 * 1024','''    // Bounded archive expansion. Never remove path, symlink, entry-count,
    // signature, identity or entitlement checks to accommodate large IPAs.
    private static let maximumExpandedBytes: UInt64 = 3 * 1024 * 1024 * 1024

    static func archiveExpansionFits(existing: UInt64, entry: UInt64) -> Bool {
        entry <= maximumExpandedBytes && existing <= maximumExpandedBytes - entry
    }

    static func hasWorkspaceCapacity(expanded: UInt64, free: UInt64) -> Bool {
        // Allow for extracted contents and a second output copy, plus reserve.
        guard expanded <= maximumExpandedBytes else { return false }
        return free >= expanded * 2 + 256 * 1024 * 1024
    }''')
edit(p,'''                  seen.count <= 30_000, UInt64(entry.uncompressedSize) <= Self.maximumExpandedBytes - expanded
            else { throw LocalSigningFailure.archive }
            expanded += UInt64(entry.uncompressedSize)''','''                  seen.count <= 30_000
            else { throw LocalSigningFailure.archive }
            guard Self.archiveExpansionFits(existing: expanded, entry: UInt64(entry.uncompressedSize))
            else { throw LocalSigningFailure.expandedLimit }
            expanded += UInt64(entry.uncompressedSize)''')
edit(p,'''        guard appRoots.count == 1, let root = appRoots.first else { throw LocalSigningFailure.archive }
        for (entry, destination) in files.sorted(by: { $0.1.path < $1.1.path }) {''','''        guard appRoots.count == 1, let root = appRoots.first else { throw LocalSigningFailure.archive }
        guard let space = try? fm.attributesOfFileSystem(forPath: inputRoot.path),
              let free = space[.systemFreeSize] as? NSNumber,
              Self.hasWorkspaceCapacity(expanded: expanded, free: free.uint64Value)
        else { throw LocalSigningFailure.insufficientSpace }
        for (entry, destination) in files.sorted(by: { $0.1.path < $1.1.path }) {''')
translations={
"local-sign-expanded-limit":("The uncompressed IPA exceeds the 3 GB limit (IPA-03).","حجم ملف IPA بعد فك الضغط يتجاوز الحد 3 GB (IPA-03)."),
"local-sign-insufficient-space":("Not enough available storage to safely unpack and re-sign this IPA (IPA-04).","المساحة المتاحة لا تكفي لفك وتوقيع ملف IPA بأمان (IPA-04).")
}
for i,lang in enumerate(("en","ar")):
    q=root/(lang+".lproj")/"Localizable.strings"
    s=q.read_text()
    for k,v in translations.items():
        assert k not in s
        s+='\n"'+k+'" = "'+v[i]+'";'
    q.write_text(s+"\n")
Path("ios/Tests/LocalSigningCapacityTests.swift").write_text('''#if IPA_WATCH_LOCAL_SIGNING
import XCTest
@testable import IPAWatch

final class LocalSigningCapacityTests: XCTestCase {
    func testExpansionLimitIncludesMadeiraSizedPayloadAndRejectsOverflow() {
        let limit: UInt64 = 3 * 1024 * 1024 * 1024
        XCTAssertTrue(LocalSigningOperation.archiveExpansionFits(existing: 0, entry: 1_691_271_072))
        XCTAssertTrue(LocalSigningOperation.archiveExpansionFits(existing: limit - 1, entry: 1))
        XCTAssertFalse(LocalSigningOperation.archiveExpansionFits(existing: limit, entry: 1))
        XCTAssertFalse(LocalSigningOperation.archiveExpansionFits(existing: UInt64.max, entry: 1))
        XCTAssertFalse(LocalSigningOperation.archiveExpansionFits(existing: 0, entry: UInt64.max))
    }

    func testDiskSpaceMustAccommodateTwoCopiesAndReserve() {
        let expanded: UInt64 = 1_691_271_072
        let needed = expanded * 2 + 256 * 1024 * 1024
        XCTAssertTrue(LocalSigningOperation.hasWorkspaceCapacity(expanded: expanded, free: needed))
        XCTAssertFalse(LocalSigningOperation.hasWorkspaceCapacity(expanded: expanded, free: needed - 1))
        XCTAssertFalse(LocalSigningOperation.hasWorkspaceCapacity(expanded: UInt64.max, free: UInt64.max))
    }
}
#endif
''')

# User-facing wording only; provider selection, key storage and consent are unchanged.
edit(root/"en.lproj"/"Localizable.strings",
     '"personal-ai-toggle" = "Use your API key";',
     '"personal-ai-toggle" = "Choose your AI agent";')
edit(root/"ar.lproj"/"Localizable.strings",
     '"personal-ai-toggle" = "استخدم مفتاحك";',
     '"personal-ai-toggle" = "اختر وكيل الذكاء الاصطناعي";')

# All nine supported UI languages: label plus the new install guidance and diagnostics.
import re
import json
localized_keys=("personal-ai-toggle","local-sign-expanded-limit","local-sign-insufficient-space","local-paired-active-method","local-paired-optional-guide","local-paired-pair-first","local-paired-dns-guide","local-paired-open-settings")
other_languages={"es":["Elige tu agente de IA","El IPA descomprimido supera el límite de 3 GB (IPA-03).","No hay espacio suficiente para descomprimir y volver a firmar este IPA de forma segura (IPA-04).","Método de instalación: emparejado (beta). Cámbialo en los ajustes avanzados de firma.","Alternativa opcional a la instalación normal. Conecta LocalDevVPN y activa esta opción solo si quieres instalar mediante emparejamiento.","Primero empareja este iPhone en Ajustes.","No se pudo verificar la dirección HTTPS local. Prueba otra red o activa la instalación emparejada opcional en los ajustes avanzados después de conectar LocalDevVPN.","Abrir ajustes de instalación emparejada"],"fr":["Choisissez votre agent IA","L’IPA décompressé dépasse la limite de 3 Go (IPA-03).","Espace disponible insuffisant pour décompresser et signer à nouveau cet IPA en toute sécurité (IPA-04).","Méthode d’installation : jumelage (bêta). Modifiez-la dans les réglages avancés de signature.","Alternative facultative à l’installation normale. Connectez LocalDevVPN et activez cette option uniquement si vous souhaitez installer via le jumelage.","Jumelez d’abord cet iPhone dans Réglages.","L’adresse HTTPS locale n’a pas pu être vérifiée. Essayez un autre réseau ou activez l’installation par jumelage dans les réglages avancés après avoir connecté LocalDevVPN.","Ouvrir les réglages d’installation par jumelage"],"de":["KI-Agent auswählen","Die entpackte IPA überschreitet das Limit von 3 GB (IPA-03).","Nicht genügend freier Speicher, um diese IPA sicher zu entpacken und erneut zu signieren (IPA-04).","Installationsmethode: Kopplung (Beta). In den erweiterten Signiereinstellungen ändern.","Optionale Alternative zur normalen Installation. Verbinde LocalDevVPN und aktiviere diese Option nur, wenn du über die Kopplung installieren möchtest.","Kopple dieses iPhone zuerst in den Einstellungen.","Die lokale HTTPS-Adresse konnte nicht überprüft werden. Versuche ein anderes Netzwerk oder aktiviere nach dem Verbinden von LocalDevVPN die optionale gekoppelte Installation in den erweiterten Einstellungen.","Einstellungen für gekoppelte Installation öffnen"],"ja":["AIエージェントを選択","展開後のIPAが3 GBの上限を超えています（IPA-03）。","このIPAを安全に展開して再署名するための空き容量が不足しています（IPA-04）。","インストール方法：ペアリング（ベータ）。署名の詳細設定で変更できます。","通常のインストールに代わる任意の方法です。LocalDevVPNに接続し、ペアリング経由でインストールする場合のみ有効にしてください。","先に設定でこのiPhoneをペアリングしてください。","ローカルHTTPSアドレスを確認できませんでした。別のネットワークを試すか、LocalDevVPNに接続後、詳細設定でペアリングによるインストールを有効にしてください。","ペアリングによるインストール設定を開く"],"ko":["AI 에이전트 선택","압축 해제된 IPA가 3 GB 제한을 초과했습니다(IPA-03).","이 IPA를 안전하게 압축 해제하고 다시 서명할 저장 공간이 부족합니다(IPA-04).","설치 방법: 페어링(베타). 고급 서명 설정에서 변경할 수 있습니다.","일반 설치의 선택적 대안입니다. LocalDevVPN에 연결하고 페어링으로 설치하려는 경우에만 켜세요.","먼저 설정에서 이 iPhone을 페어링하세요.","로컬 HTTPS 주소를 확인할 수 없습니다. 다른 네트워크를 사용하거나 LocalDevVPN에 연결한 후 고급 설정에서 페어링 설치를 활성화하세요.","페어링 설치 설정 열기"],"hi":["अपना AI एजेंट चुनें","अनज़िप की गई IPA फ़ाइल 3 GB की सीमा से बड़ी है (IPA-03)।","इस IPA को सुरक्षित रूप से अनज़िप और दोबारा साइन करने के लिए पर्याप्त स्टोरेज नहीं है (IPA-04)।","इंस्टॉल करने का तरीका: पेयरिंग (बीटा)। उन्नत साइनिंग सेटिंग में बदलें।","सामान्य इंस्टॉलेशन का वैकल्पिक तरीका। LocalDevVPN से कनेक्ट करें और इसे केवल तभी चालू करें जब पेयरिंग के ज़रिए इंस्टॉल करना चाहें।","पहले सेटिंग में इस iPhone को पेयर करें।","स्थानीय HTTPS पते की पुष्टि नहीं हो सकी। किसी दूसरे नेटवर्क को आज़माएँ या LocalDevVPN से कनेक्ट करने के बाद उन्नत सेटिंग में पेयरिंग द्वारा इंस्टॉलेशन चालू करें।","पेयरिंग इंस्टॉलेशन की सेटिंग खोलें"],"ur":["اپنا AI ایجنٹ منتخب کریں","ان زپ کی گئی IPA فائل 3 GB کی حد سے بڑی ہے (IPA-03)۔","اس IPA کو محفوظ طریقے سے ان زپ اور دوبارہ سائن کرنے کے لیے کافی اسٹوریج دستیاب نہیں ہے (IPA-04)۔","انسٹالیشن کا طریقہ: پیئرنگ (بیٹا)۔ اسے اعلیٰ درجے کی سائننگ ترتیبات میں تبدیل کریں۔","عام انسٹالیشن کا اختیاری متبادل۔ LocalDevVPN سے جڑیں اور اسے صرف اس وقت فعال کریں جب پیئرنگ سے انسٹال کرنا ہو۔","پہلے ترتیبات میں اس iPhone کو پیئر کریں۔","مقامی HTTPS پتے کی تصدیق نہیں ہو سکی۔ دوسرا نیٹ ورک آزمائیں یا LocalDevVPN سے جڑنے کے بعد اعلیٰ درجے کی ترتیبات میں پیئرنگ انسٹالیشن فعال کریں۔","پیئرنگ انسٹالیشن کی ترتیبات کھولیں"]}
for lang, values in other_languages.items():
    assert len(values)==len(localized_keys)
    q=root/(lang+".lproj")/"Localizable.strings"
    s=q.read_text()
    for key,value in zip(localized_keys,values):
        pattern=r'^"'+re.escape(key)+r'"\s*=\s*"[^"\n]*";\s*$'
        line='"'+key+'" = '+json.dumps(value,ensure_ascii=False)+';'
        s,count=re.subn(pattern,lambda _:line,s,flags=re.M)
        assert count<=1,(lang,key)
        if count==0:s+='\n'+line+'\n'
    q.write_text(s)
for lang in ("en","ar","es","fr","de","ja","ko","hi","ur"):
    s=(root/(lang+".lproj")/"Localizable.strings").read_text()
    for key in localized_keys:
        assert s.count('"'+key+'" =')==1,(lang,key)

# Update notifications report the available release, not an assumed installation.
notice=root/"UpdateNotifications.swift"
edit(notice,'''    let iconURL: URL?
}

@MainActor
protocol NotificationDelivery''','''    let iconURL: URL?

    func notificationBody(format: String = WatchLanguage.text("notification-update-available-format")) -> String {
        String(format: format, version)
    }
}

@MainActor
protocol NotificationDelivery''')
edit(notice,'''        let installed = update.installed.isEmpty ? WatchLanguage.text("unknown-version") : update.installed
        content.body = String(format: WatchLanguage.text("Installed %@ · Update %@"), installed, update.version)''','''        content.body = update.notificationBody()''')
labels={"en":"Update available: %@","ar":"يتوفر تحديث: %@","es":"Actualización disponible: %@","fr":"Mise à jour disponible : %@","de":"Update verfügbar: %@","ja":"アップデートがあります：%@","ko":"업데이트 가능: %@","hi":"अपडेट उपलब्ध है: %@","ur":"اپ ڈیٹ دستیاب ہے: %@"}
for lang,label in labels.items():
    q=root/(lang+".lproj")/"Localizable.strings"
    s=q.read_text()
    assert '"notification-update-available-format"' not in s
    q.write_text(s+'\n"notification-update-available-format" = '+json.dumps(label,ensure_ascii=False)+';\n')
Path("ios/Tests/UpdateNotificationWordingTests.swift").write_text('''import XCTest
@testable import IPAWatch

final class UpdateNotificationWordingTests: XCTestCase {
    func testUpdateNotificationDoesNotClaimStoredBaselineIsInstalled() {
        let notice = UpdateNotice(id: "notice", appID: "app", name: "Madeira",
            installed: "0.2.0", version: "0.3.0", iconData: nil, iconURL: nil)
        XCTAssertEqual(notice.notificationBody(format: "Update available: %@"), "Update available: 0.3.0")
        XCTAssertFalse(notice.notificationBody(format: "Update available: %@").contains("0.2.0"))
        let unknown = UpdateNotice(id: "notice", appID: "app", name: "Madeira",
            installed: "", version: "0.3.0", iconData: nil, iconURL: nil)
        XCTAssertEqual(unknown.notificationBody(format: "Update available: %@"), "Update available: 0.3.0")
    }
}
''')
