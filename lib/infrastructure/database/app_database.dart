import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// SQLite 数据库（零代码生成，手写 schema 与索引）。
class AppDatabase {
  static const int version = 2;
  static AppDatabase? _instance;
  final String path;

  AppDatabase(this.path);

  static Future<AppDatabase> getInstance() async {
    if (_instance != null) return _instance!;
    final dir = await getDatabasesPath();
    _instance = AppDatabase(p.join(dir, 'quiz_app.db'));
    return _instance!;
  }

  /// 供集成测试注入临时路径。
  static Future<AppDatabase> forPath(String dbPath) => openAt(dbPath);

  Future<Database> open() async {
    if (_db != null) return _db!;
    final inst = await openAt(path);
    _db = await inst.database;
    return _db!;
  }

  static Future<AppDatabase> openAt(String dbPath) async {
    final db = await openDatabase(
      dbPath,
      version: version,
      onCreate: (database, v) async {
        await _createPhase2Tables(database);
        await database.execute('''
          CREATE TABLE documents (
            id TEXT PRIMARY KEY,
            file_name TEXT NOT NULL,
            format TEXT NOT NULL,
            file_size INTEGER NOT NULL DEFAULT 0,
            raw_path TEXT NOT NULL,
            imported_at INTEGER NOT NULL,
            status TEXT NOT NULL,
            question_count INTEGER NOT NULL DEFAULT 0,
            needs_review_count INTEGER NOT NULL DEFAULT 0,
            parse_report_json TEXT,
            error_message TEXT
          )
        ''');
        await database.execute('''
          CREATE TABLE questions (
            id TEXT PRIMARY KEY,
            document_id TEXT NOT NULL,
            source_page INTEGER NOT NULL DEFAULT 0,
            section TEXT NOT NULL DEFAULT '',
            q_no INTEGER NOT NULL DEFAULT 0,
            type TEXT NOT NULL,
            stem TEXT NOT NULL DEFAULT '',
            options_json TEXT NOT NULL DEFAULT '[]',
            answer TEXT NOT NULL DEFAULT '',
            explanation TEXT NOT NULL DEFAULT '',
            has_formula INTEGER NOT NULL DEFAULT 0,
            confidence REAL NOT NULL DEFAULT 1.0,
            review_status TEXT NOT NULL,
            conflict_note TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await database.execute(
          'CREATE INDEX idx_questions_doc_order ON questions(document_id, source_page, q_no)',
        );
        await database.execute(
          'CREATE INDEX idx_questions_review ON questions(document_id, review_status)',
        );
        // Phase 2/3 预留表
        await database.execute('''
          CREATE TABLE IF NOT EXISTS attempts (
            id TEXT PRIMARY KEY,
            question_id TEXT NOT NULL,
            session_id TEXT NOT NULL,
            mode TEXT NOT NULL,
            user_answer TEXT NOT NULL,
            is_correct INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            answered_at INTEGER NOT NULL
          )
        ''');
        await database.execute('''
          CREATE INDEX IF NOT EXISTS idx_attempts_q ON attempts(question_id, answered_at)
        ''');
        await database.execute('''
          CREATE TABLE IF NOT EXISTS mistakes (
            question_id TEXT PRIMARY KEY,
            wrong_count INTEGER NOT NULL DEFAULT 0,
            last_wrong_at INTEGER NOT NULL,
            correct_streak INTEGER NOT NULL DEFAULT 0,
            reason_tag TEXT,
            is_active INTEGER NOT NULL DEFAULT 1
          )
        ''');
        await database.execute('''
          CREATE TABLE IF NOT EXISTS recite_progress (
            document_id TEXT PRIMARY KEY,
            last_question_id TEXT,
            last_position INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
          )
        ''');
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createPhase2Tables(database);
        }
      },
    );
    return AppDatabase(dbPath).._db = db;
  }

  /// Phase 2 增量表与索引（幂等，v1 升级时直接补齐，不触碰 Phase 1 数据）。
  static Future<void> _createPhase2Tables(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS recite_marks (
        question_id TEXT PRIMARY KEY,
        mark TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await database.execute(
      'CREATE INDEX IF NOT EXISTS idx_attempts_session ON attempts(session_id, answered_at)',
    );
    await database.execute(
      'CREATE INDEX IF NOT EXISTS idx_mistakes_active ON mistakes(is_active, last_wrong_at)',
    );
  }

  Database? _db;

  Future<Database> get database async => _db ??= await open();

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
