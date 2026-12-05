# FitPulse AI · App móvil (Flutter)

Cliente multiplataforma en Flutter 3.47 con Dart 3.13. Usa Riverpod 3 para el estado, Dio 5 para HTTP y flutter_secure_storage para los tokens.

## Estructura

```
lib/
├── main.dart                 # ProviderScope + arranque
├── app.dart                  # MaterialApp, puerta de sesión y barra inferior (Hoy · Entreno · Nutrición)
├── core/
│   ├── config/               # URL de la API según plataforma (--dart-define=API_BASE_URL)
│   ├── network/              # Dio con token Bearer y refresco automático; ApiException
│   ├── storage/              # Tokens en almacenamiento seguro
│   ├── theme/                # Material 3 y colores de riesgo
│   ├── utils/                # Fechas y formatos
│   └── widgets/              # Estados de carga, vacío y error; etiqueta «Estimación orientativa»
└── features/
    ├── auth/                 # data · domain · presentation (login, registro, sesión)
    ├── dashboard/            # Panel del día
    ├── training/             # Check-in, ajuste por fatiga, comparativa e historial
    └── nutrition/            # Diario, resumen, escáner de etiquetas y cartas
```

## Primera vez: generar las carpetas de plataforma

El repositorio incluye solo el código (`lib/`, `test/`, `pubspec.yaml`). Las carpetas `android/`, `ios/` y `web/` las genera Flutter. Desde `mobile_app/`:

```powershell
flutter create . --project-name fitpulse_app --org dev.fitpulse --platforms android,ios,web
flutter pub get
flutter analyze
flutter test
```

`flutter create .` no sobrescribe los archivos que ya existen. El `android/app/src/debug/AndroidManifest.xml` del repositorio permite HTTP sin cifrar en modo debug, que hace falta para hablar con `http://10.0.2.2:8000` desde el emulador.

## Ejecutar

Primero arranca la API desde `backend/`, con el entorno virtual activo:

```powershell
uvicorn app.main:app --reload --host 0.0.0.0
```

Después, desde `mobile_app/`:

```powershell
flutter devices                    # lista emuladores y navegadores
flutter run -d chrome              # web: F12 y vista de dispositivo móvil
flutter run -d emulator-5554       # emulador Android (usa 10.0.2.2 automáticamente)
flutter run --dart-define=API_BASE_URL=http://192.168.1.50:8000   # móvil físico en tu wifi
```

Cuentas demo: `maria@fitpulse.dev` / `Demo1234!` (con consentimiento de IA) y `carlos@fitpulse.dev` / `Demo1234!` (sin consentimiento: sirve para enseñar el aviso RGPD).

## iOS

Compilar para iOS exige un Mac con Xcode. El código es el mismo; antes de compilar, añade a `ios/Runner/Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Para escanear etiquetas nutricionales y cartas de restaurante.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Para elegir fotos de etiquetas o cartas.</string>
<key>NSAppTransportSecurity</key>
<dict><key>NSAllowsLocalNetworking</key><true/></dict>
```
