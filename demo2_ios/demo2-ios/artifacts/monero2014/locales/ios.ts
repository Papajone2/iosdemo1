const languages = ['es', 'de', 'fr', 'pt', 'ru', 'zh-Hans', 'ja', 'ko', 'tr', 'hi'];
const rows: Record<string, string[]> = {
  'Inactivity includes time in the background. Turn this off to stay unlocked until the app process closes. The operating system may close background apps. Sync pauses in the background either way.': [
    'La inactividad incluye el tiempo en segundo plano. Desactiva esta opción para mantener el desbloqueo hasta que se cierre el proceso. El sistema operativo puede cerrar aplicaciones en segundo plano. La sincronización se pausa en segundo plano en cualquier caso.',
    'Inaktivität umfasst die Zeit im Hintergrund. Deaktiviere dies, um bis zum Ende des App-Prozesses entsperrt zu bleiben. Das Betriebssystem kann Hintergrund-Apps beenden. Die Synchronisierung pausiert im Hintergrund in jedem Fall.',
    'L’inactivité inclut le temps passé en arrière-plan. Désactivez cette option pour rester déverrouillé jusqu’à la fermeture du processus. Le système peut fermer les applications en arrière-plan. La synchronisation y est toujours suspendue.',
    'A inatividade inclui o tempo em segundo plano. Desative para manter o desbloqueio até o processo fechar. O sistema operacional pode fechar aplicativos em segundo plano. A sincronização pausa em segundo plano de qualquer forma.',
    'Время в фоне учитывается как бездействие. Отключите эту настройку, чтобы сохранять разблокировку до завершения процесса приложения. ОС может закрывать фоновые приложения. Синхронизация в фоне в любом случае приостанавливается.',
    '闲置时间包括后台运行时间。关闭此选项后，将保持解锁直到应用进程结束。操作系统可能关闭后台应用。无论如何，同步都会在后台暂停。',
    'バックグラウンドの時間も無操作時間に含まれます。オフにするとアプリのプロセス終了までロック解除を維持します。OSがバックグラウンドのアプリを終了することがあります。同期はいずれの場合もバックグラウンドで一時停止します。',
    '백그라운드 시간도 비활성 시간에 포함됩니다. 끄면 앱 프로세스가 종료될 때까지 잠금 해제가 유지됩니다. 운영체제가 백그라운드 앱을 종료할 수 있습니다. 동기화는 어느 경우든 백그라운드에서 일시 중지됩니다.',
    'Hareketsizlik arka plandaki süreyi de kapsar. Uygulama işlemi kapanana kadar kilidi açık tutmak için bunu kapatın. İşletim sistemi arka plan uygulamalarını kapatabilir. Eşitleme her durumda arka planda duraklar.',
    'निष्क्रियता में बैकग्राउंड का समय भी शामिल है। ऐप प्रक्रिया बंद होने तक अनलॉक रखने के लिए इसे बंद करें। ऑपरेटिंग सिस्टम बैकग्राउंड ऐप बंद कर सकता है। दोनों स्थितियों में बैकग्राउंड में सिंक रुकता है।',
  ],
  'On iPhone, Tor requires a separately available SOCKS5 proxy at 127.0.0.1:9050 and a v3 onion node. Installing a VPN or Orbot alone does not guarantee this proxy is available. There is no embedded Tor service. Connections fail closed without the proxy; price requests are disabled. iPhone Tor connectivity has not been verified.': [
    'En iPhone, Tor necesita un proxy SOCKS5 disponible por separado en 127.0.0.1:9050 y un nodo onion v3. Instalar una VPN u Orbot no garantiza ese proxy. No hay servicio Tor integrado. Sin el proxy se bloquean las conexiones; las consultas de precios se desactivan. La conectividad Tor en iPhone no se ha verificado.',
    'Auf dem iPhone erfordert Tor einen separat verfügbaren SOCKS5-Proxy unter 127.0.0.1:9050 und einen v3-Onion-Node. Eine VPN- oder Orbot-Installation garantiert diesen Proxy nicht. Tor ist nicht integriert. Ohne Proxy werden Verbindungen blockiert; Preisabfragen sind deaktiviert. Tor auf dem iPhone wurde nicht verifiziert.',
    'Sur iPhone, Tor nécessite un proxy SOCKS5 disponible séparément sur 127.0.0.1:9050 et un nœud onion v3. Installer un VPN ou Orbot ne garantit pas ce proxy. Aucun service Tor n’est intégré. Sans proxy, les connexions sont bloquées ; les requêtes de prix sont désactivées. Tor sur iPhone n’a pas été vérifié.',
    'No iPhone, Tor exige um proxy SOCKS5 disponível separadamente em 127.0.0.1:9050 e um nó onion v3. Instalar VPN ou Orbot não garante esse proxy. Não há serviço Tor integrado. Sem o proxy, as conexões são bloqueadas; consultas de preços ficam desativadas. A conectividade Tor no iPhone não foi verificada.',
    'На iPhone для Tor нужен отдельно доступный SOCKS5-прокси на 127.0.0.1:9050 и узел onion v3. Установка VPN или Orbot сама по себе не гарантирует доступность прокси. Встроенного Tor нет. Без прокси соединения блокируются; запросы цен отключены. Работа Tor на iPhone не проверена.',
    '在 iPhone 上，Tor 需要单独可用的 127.0.0.1:9050 SOCKS5 代理和 v3 onion 节点。仅安装 VPN 或 Orbot 不保证代理可用。应用未内置 Tor 服务。没有代理时连接将被阻止；价格请求会禁用。iPhone 上的 Tor 连通性尚未验证。',
    'iPhoneでTorを使うには、127.0.0.1:9050で別途利用できるSOCKS5プロキシとv3 onionノードが必要です。VPNやOrbotのインストールだけではプロキシの利用は保証されません。Torは内蔵されていません。プロキシがなければ接続は遮断され、価格リクエストも無効になります。iPhoneでのTor接続は未検証です。',
    'iPhone에서 Tor를 사용하려면 127.0.0.1:9050의 별도 SOCKS5 프록시와 v3 onion 노드가 필요합니다. VPN이나 Orbot 설치만으로 프록시 사용이 보장되지는 않습니다. 내장 Tor 서비스는 없습니다. 프록시가 없으면 연결이 차단되며 가격 요청도 비활성화됩니다. iPhone의 Tor 연결은 검증되지 않았습니다.',
    'iPhone’da Tor için 127.0.0.1:9050 adresinde ayrıca kullanılabilir bir SOCKS5 vekili ve v3 onion düğümü gerekir. Yalnızca VPN veya Orbot kurmak bu vekili garanti etmez. Gömülü Tor hizmeti yoktur. Vekil yoksa bağlantılar engellenir; fiyat istekleri devre dışıdır. iPhone Tor bağlantısı doğrulanmamıştır.',
    'iPhone पर Tor के लिए 127.0.0.1:9050 पर अलग से उपलब्ध SOCKS5 प्रॉक्सी और v3 onion नोड चाहिए। केवल VPN या Orbot लगाने से इस प्रॉक्सी की उपलब्धता सुनिश्चित नहीं होती। कोई अंतर्निहित Tor सेवा नहीं है। प्रॉक्सी न होने पर कनेक्शन अवरुद्ध रहते हैं; कीमत अनुरोध बंद रहते हैं। iPhone पर Tor कनेक्टिविटी सत्यापित नहीं है।',
  ],
};

export function withIosMessages(language: string, original: Record<string, string>) {
  const index = languages.indexOf(language);
  if (index < 0) return original;
  for (const [key, translations] of Object.entries(rows)) original[key] = translations[index];
  return original;
}
