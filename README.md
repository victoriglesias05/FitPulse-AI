# FitPulse AI

Aplicación multiplataforma de entrenamiento y nutrición con **ajuste dinámico por fatiga** y **escáner multimodal** de etiquetas nutricionales y cartas de restaurante.

Trabajo de Fin de Ciclo — Desarrollo de Aplicaciones Multiplataforma (DAM).
Autor: **Víctor Iglesias Martín**. *FitPulse AI* es el nombre provisional.

> 🚧 Proyecto en desarrollo. Consulta el [estado actual](#estado-actual).

## Idea

- **Ajuste por fatiga real:** antes de entrenar indicas fatiga, sueño, tiempo y material; la app adapta la sesión del día y guarda la original y la ajustada.
- **Escáner multimodal:** a partir de una foto de una etiqueta o de una carta, estima los nutrientes y sugiere lo que mejor encaja con tu objetivo. Son siempre estimaciones orientativas.
- **Programas por objetivo:** perder grasa, ganar músculo, definir, fuerza, en casa o sin material, con recomendación personalizada.

**Principio de diseño:** la IA propone y el servidor decide. Cada respuesta de la IA se valida contra un contrato estricto y unas reglas de seguridad. Si la IA falla, el servidor aplica una alternativa determinista.

## Tecnologías

| Capa | Tecnología |
|---|---|
| Cliente | Flutter (Dart 3), Riverpod, Dio |
| Servidor | Python 3.12, FastAPI, Pydantic v2, SQLAlchemy 2.0, JWT |
| Base de datos | PostgreSQL 16 |
| IA | Pasarela propia con validación y respaldo (proveedor simulado en desarrollo) |
| Entorno | Docker Compose, pytest, flutter test |

## Estructura

```
fitpulse-ai/
├── backend/        API REST (FastAPI) + reglas deterministas + capa de IA + tests
├── database/       schema.sql, seed.sql, migrations/ y tests de integridad
├── mobile_app/     Cliente Flutter (Android y, donde aplique, escritorio/web)
├── docs/           Contratos de la API, JSON Schemas, diagramas y memoria
└── docker-compose.yml
```

## Puesta en marcha (Windows, sin Docker)

1. **Base de datos** (PostgreSQL 16, usuario y base `fitpulse`):
   ```powershell
   $env:Path += ";C:\Program Files\PostgreSQL\16\bin"
   $db = "postgresql://fitpulse:fitpulse@localhost:5432/fitpulse"
   psql -v ON_ERROR_STOP=1 -d $db -f database/schema.sql
   psql -v ON_ERROR_STOP=1 -d $db -f database/seed.sql
   psql -v ON_ERROR_STOP=1 -d $db -f database/migrations/001_program_templates.sql
   ```
2. **Servidor:**
   ```powershell
   cd backend
   python -m venv .venv
   .\.venv\Scripts\Activate.ps1
   pip install -e ".[dev]"
   copy ..\.env.example .env
   uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
   ```
   Documentación interactiva: http://localhost:8000/docs
3. **App** (con el emulador Android arrancado):
   ```powershell
   cd mobile_app
   flutter pub get
   flutter run
   ```

Con Docker basta con ejecutar `docker compose up --build` en la raíz.

**Usuarios de demostración:** pulsa «María» o «Carlos» en la pantalla de inicio de sesión.

## Pruebas

```powershell
cd backend;    pytest -v
cd mobile_app; flutter analyze; flutter test
```

## Estado actual

- [x] Fase 1: especificación y arquitectura
- [x] Fase 2: modelo de datos y contratos de la API
- [x] Fase 3: servidor FastAPI, motor de fatiga, escáner, pasarela de IA y tests
- [ ] Fase 4: cliente Flutter. Hecho: Hoy, Entreno, Nutrición, escáner, bienvenida, perfil y programas. Pendiente: sesión en curso y progreso.
- [ ] Fase 5: despliegue, demo y memoria final
