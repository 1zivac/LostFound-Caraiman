import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data/models.dart';
import 'data/repository.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final api = const String.fromEnvironment('API_BASE_URL');
  final state = LostState(
    api.isEmpty ? MockLostRepository() : HttpLostRepository(api),
    prefs,
  );
  await state.load();
  runApp(
    ChangeNotifierProvider.value(value: state, child: const LostFoundApp()),
  );
}

const forest = Color(0xff35654b), paper = Color(0xfff5f4ed);

class LostState extends ChangeNotifier {
  LostState(this.repo, this.prefs);
  final LostRepository repo;
  final SharedPreferences prefs;
  List<LostItem> items = [], mine = [];
  List<Claim> claims = [];
  String? token, error;
  String userName = 'Гость';
  bool busy = false;
  int get userId {
    if (repo is MockLostRepository) return 99;
    try {
      final p = token!.split('.')[1];
      final data =
          jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(p))))
              as Map;
      return (data['sub'] as num).toInt();
    } catch (_) {
      return -1;
    }
  }

  Future<void> load() async {
    final b = prefs.getString('lf_board');
    if (b != null)
      items = (jsonDecode(b) as List).map((x) => LostItem.fromJson(x)).toList();
    final m = prefs.getString('lf_mine');
    if (m != null)
      mine = (jsonDecode(m) as List).map((x) => LostItem.fromJson(x)).toList();
    final cs = prefs.getString('lf_claims');
    if (cs != null)
      claims = (jsonDecode(cs) as List).map((x) => Claim.fromJson(x)).toList();
    final t = prefs.getString('lf_token');
    if (t != null) {
      token = t;
      userName = prefs.getString('lf_name') ?? 'Студент';
      if (repo is HttpLostRepository) (repo as HttpLostRepository).useToken(t);
      try {
        await refresh();
      } catch (_) {}
    }
    if (items.isEmpty) {
      try {
        items = await repo.board();
      } catch (_) {
        items = await MockLostRepository().board();
      }
    }
    notifyListeners();
  }

  Future<void> _cache() async {
    await prefs.setString(
      'lf_board',
      jsonEncode(items.map((x) => x.toJson()).toList()),
    );
    await prefs.setString(
      'lf_mine',
      jsonEncode(mine.map((x) => x.toJson()).toList()),
    );
    await prefs.setString(
      'lf_claims',
      jsonEncode(claims.map((x) => x.toJson()).toList()),
    );
  }

  Future<void> refresh({
    String type = 'Все',
    String search = '',
    String location = '',
  }) async {
    if (token != null) {
      if (repo is MockLostRepository) {
        await _cache();
        notifyListeners();
        return;
      }
      items = await repo.board(type: type, search: search, location: location);
      mine = await repo.myItems(token!);
      claims = await repo.myClaims(token!);
      await _cache();
      notifyListeners();
    }
  }

  Future<void> login(
    String email,
    String password, {
    String name = '',
    bool register = false,
  }) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (register) {
        await repo.register(name, email, password);
        userName = name;
        token =
            repo is HttpLostRepository
                ? (repo as HttpLostRepository).currentToken
                : await repo.login(email, password);
      } else {
        userName = email.split('@').first;
        token = await repo.login(email, password);
      }
      token ??= 'demo-token';
      await prefs.setString('lf_token', token!);
      await prefs.setString('lf_name', userName);
      await refresh();
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    }
    busy = false;
    notifyListeners();
  }

  Future<LostItem> saveItem({
    int id = 0,
    required String type,
    required String title,
    required String description,
    required String location,
    required String date,
    required String imageUrl,
  }) async {
    final x = LostItem(
      id: id,
      type: type,
      title: title,
      description: description,
      location: location,
      date: date,
      imageUrl: imageUrl,
      ownerId: 99,
      status: 'Открыто',
    );
    final saved = await repo.saveItem(token ?? 'demo-token', x);
    if (repo is MockLostRepository) {
      mine.removeWhere((v) => v.id == saved.id);
      items.removeWhere((v) => v.id == saved.id);
      mine.insert(0, saved);
      items.insert(0, saved);
      await _cache();
      notifyListeners();
    } else {
      await refresh();
    }
    return saved;
  }

  Future<Claim> claim(int id, String proof) async {
    final x = await repo.createClaim(token ?? 'demo-token', id, proof);
    if (repo is MockLostRepository) {
      claims.insert(0, x);
      await prefs.setString(
        'lf_chat_${x.id}',
        jsonEncode(
          (await repo.messages(
            token ?? 'demo-token',
            x.id,
          )).map((m) => m.toJson()).toList(),
        ),
      );
      await _cache();
      notifyListeners();
    } else {
      await refresh();
    }
    return x;
  }

  Future<void> message(int id, String text) async {
    await repo.sendMessage(token ?? 'demo-token', id, text);
    if (repo is MockLostRepository) {
      await prefs.setString(
        'lf_chat_$id',
        jsonEncode(
          (await repo.messages(
            token ?? 'demo-token',
            id,
          )).map((m) => m.toJson()).toList(),
        ),
      );
    }
  }

  Future<List<ChatMessage>> getMessages(int id) async {
    final cached = prefs.getString('lf_chat_$id');
    if (cached != null && repo is MockLostRepository)
      return (jsonDecode(cached) as List)
          .map((x) => ChatMessage.fromJson(x))
          .toList();
    return repo.messages(token ?? 'demo-token', id);
  }

  Future<void> accept(int id) async {
    await repo.acceptClaim(token ?? 'demo-token', id);
    if (repo is MockLostRepository) {
      final i = claims.indexWhere((x) => x.id == id);
      if (i >= 0) {
        final x = claims[i];
        claims[i] = Claim(
          id: x.id,
          itemId: x.itemId,
          message: x.message,
          status: 'Принята',
          itemTitle: x.itemTitle,
        );
      }
      final ci = items.indexWhere(
        (x) => x.id == (i >= 0 ? claims[i].itemId : -1),
      );
      if (ci >= 0) {
        final x = items[ci];
        items[ci] = LostItem(
          id: x.id,
          type: x.type,
          title: x.title,
          description: x.description,
          location: x.location,
          date: x.date,
          imageUrl: x.imageUrl,
          ownerId: x.ownerId,
          status: 'Возвращено',
        );
      }
      await _cache();
      notifyListeners();
    } else {
      await refresh();
    }
  }

  Future<void> close(int id) async {
    await repo.closeItem(token ?? 'demo-token', id);
    if (repo is MockLostRepository) {
      for (final list in [items, mine]) {
        final i = list.indexWhere((x) => x.id == id);
        if (i >= 0) {
          final x = list[i];
          list[i] = LostItem(
            id: x.id,
            type: x.type,
            title: x.title,
            description: x.description,
            location: x.location,
            date: x.date,
            imageUrl: x.imageUrl,
            ownerId: x.ownerId,
            status: 'Возвращено',
          );
        }
      }
      await _cache();
      notifyListeners();
    } else {
      await refresh();
    }
  }
}

final appRouter = GoRouter(
  initialLocation: '/login',
  routes: [
    GoRoute(path: '/login', builder: (c, s) => const LoginPage()),
    GoRoute(path: '/board', builder: (c, s) => const BoardPage()),
    GoRoute(path: '/item/new', builder: (c, s) => const ItemFormPage()),
    GoRoute(
      path: '/item/:id',
      builder: (c, s) => ItemDetailPage(id: int.parse(s.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/item/:id/edit',
      builder: (c, s) => ItemFormPage(id: int.parse(s.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/claim/:id',
      builder: (c, s) => ClaimPage(itemId: int.parse(s.pathParameters['id']!)),
    ),
    GoRoute(
      path: '/chat/:id',
      builder: (c, s) => ChatPage(claimId: int.parse(s.pathParameters['id']!)),
    ),
    GoRoute(path: '/my', builder: (c, s) => const MyPage()),
    GoRoute(path: '/profile', builder: (c, s) => const ProfilePage()),
  ],
);

class LostFoundApp extends StatelessWidget {
  const LostFoundApp({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp.router(
    title: 'LostFound · Кампус',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: forest),
      scaffoldBackgroundColor: paper,
      cardTheme: const CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(13)),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    routerConfig: appRouter,
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final keyForm = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController(text: 'campus@demo.md');
  final pass = TextEditingController(text: 'demo123');
  bool registering = false;
  @override
  Widget build(BuildContext c) {
    final s = c.watch<LostState>();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: keyForm,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.travel_explore,
                          size: 55,
                          color: forest,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          registering ? 'Регистрация' : 'Бюро находок',
                          textAlign: TextAlign.center,
                          style: Theme.of(c).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Потерял или нашёл вещь в кампусе? Поможем вернуть её владельцу.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        if (registering)
                          TextFormField(
                            controller: name,
                            decoration: const InputDecoration(labelText: 'Имя'),
                            validator:
                                (v) =>
                                    (v ?? '').trim().isEmpty
                                        ? 'Укажите имя'
                                        : null,
                          ),
                        TextFormField(
                          controller: email,
                          decoration: const InputDecoration(labelText: 'Email'),
                          validator:
                              (v) =>
                                  (v ?? '').contains('@')
                                      ? null
                                      : 'Введите email',
                        ),
                        TextFormField(
                          controller: pass,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Пароль',
                          ),
                          validator:
                              (v) =>
                                  (v ?? '').length < 6
                                      ? 'Минимум 6 символов'
                                      : null,
                        ),
                        if (s.error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              s.error!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed:
                              s.busy
                                  ? null
                                  : () async {
                                    if (!keyForm.currentState!.validate())
                                      return;
                                    await s.login(
                                      email.text,
                                      pass.text,
                                      name: name.text,
                                      register: registering,
                                    );
                                    if (c.mounted && s.error == null)
                                      c.go('/board');
                                  },
                          child: Text(
                            s.busy
                                ? 'Подождите…'
                                : registering
                                ? 'Создать аккаунт'
                                : 'Войти',
                          ),
                        ),
                        TextButton(
                          onPressed:
                              () => setState(() => registering = !registering),
                          child: Text(
                            registering
                                ? 'Уже зарегистрированы? Войти'
                                : 'Создать аккаунт',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.title,
    required this.index,
    required this.child,
    this.floatingActionButton,
  });
  final String title;
  final int index;
  final Widget child;
  final Widget? floatingActionButton;
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text(title), backgroundColor: paper),
    body: child,
    floatingActionButton: floatingActionButton,
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (i) => c.go(['/board', '/my', '/profile'][i]),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          label: 'Доска',
        ),
        NavigationDestination(
          icon: Icon(Icons.inventory_2_outlined),
          label: 'Мои дела',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: 'Профиль',
        ),
      ],
    ),
  );
}

class BoardPage extends StatefulWidget {
  const BoardPage({super.key});
  @override
  State<BoardPage> createState() => _BoardPageState();
}

class _BoardPageState extends State<BoardPage> {
  String type = 'Все', q = '', place = '';
  final search = TextEditingController(), location = TextEditingController();
  @override
  Widget build(BuildContext c) {
    final s = c.watch<LostState>();
    final list =
        s.items
            .where(
              (x) =>
                  (type == 'Все' || x.type == type) &&
                  (q.isEmpty ||
                      '${x.title} ${x.description}'.toLowerCase().contains(
                        q.toLowerCase(),
                      )) &&
                  (place.isEmpty ||
                      x.location.toLowerCase().contains(place.toLowerCase())) &&
                  x.status != 'Возвращено',
            )
            .toList();
    return AppShell(
      title: 'Находки кампуса',
      index: 0,
      child: RefreshIndicator(
        onRefresh: () => s.refresh(type: type, search: q, location: place),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Давайте поможем вещам вернуться домой',
              style: Theme.of(
                c,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Поиск по названию или описанию',
              ),
              onChanged: (v) => setState(() => q = v),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: location,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.place_outlined),
                hintText: 'Фильтр по месту',
              ),
              onChanged: (v) => setState(() => place = v),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children:
                    ['Все', 'Потерял', 'Нашёл']
                        .map(
                          (x) => Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: ChoiceChip(
                              label: Text(x),
                              selected: type == x,
                              onSelected: (_) {
                                setState(() => type = x);
                                s.refresh(type: x, search: q, location: place);
                              },
                            ),
                          ),
                        )
                        .toList(),
              ),
            ),
            const SizedBox(height: 7),
            ...list.map(
              (x) => Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xffe6eee5),
                    child: _itemIcon(x.imageUrl),
                  ),
                  title: Text(
                    x.title,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text('${x.type} · ${x.location}\n${x.date}'),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => c.push('/item/${x.id}'),
                ),
              ),
            ),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Объявлений по этим условиям пока нет.',
                  textAlign: TextAlign.center,
                ),
              ),
            const SizedBox(height: 70),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => c.push('/item/new'),
        icon: const Icon(Icons.add),
        label: const Text('Объявление'),
      ),
    );
  }
}

Widget _itemIcon(String s) =>
    s.startsWith('http') || s.startsWith('data:image')
        ? const Icon(Icons.image_outlined)
        : Text(s.isEmpty ? '📦' : s, style: const TextStyle(fontSize: 21));

class ItemDetailPage extends StatelessWidget {
  const ItemDetailPage({super.key, required this.id});
  final int id;
  @override
  Widget build(BuildContext c) {
    final s = c.watch<LostState>();
    final x = s.items.firstWhere(
      (v) => v.id == id,
      orElse: () => s.mine.firstWhere((v) => v.id == id),
    );
    Widget picture = Center(
      child: Text(
        x.imageUrl.isEmpty ? '📦' : x.imageUrl,
        style: const TextStyle(fontSize: 88),
      ),
    );
    if (x.imageUrl.startsWith('http'))
      picture = ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.network(
          x.imageUrl,
          height: 210,
          fit: BoxFit.cover,
          errorBuilder:
              (_, __, ___) => const SizedBox(
                height: 120,
                child: Icon(Icons.image_not_supported),
              ),
        ),
      );
    else if (x.imageUrl.startsWith('data:image'))
      picture = ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.memory(
          base64Decode(x.imageUrl.split(',').last),
          height: 210,
          fit: BoxFit.cover,
        ),
      );
    return Scaffold(
      appBar: AppBar(title: const Text('Объявление'), backgroundColor: paper),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          picture,
          const SizedBox(height: 18),
          Chip(label: Text(x.type)),
          Text(
            x.title,
            style: Theme.of(
              c,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          Text(x.description),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.place, color: forest),
              title: Text(x.location),
              subtitle: Text('Дата: ${x.date}'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline, color: forest),
              title: Text('Статус: ${x.status}'),
            ),
          ),
          if (x.status == 'Открыто' && x.type == 'Нашёл')
            FilledButton.icon(
              onPressed: () => c.push('/claim/${x.id}'),
              icon: const Icon(Icons.volunteer_activism),
              label: const Text('Это моя вещь'),
            ),
          if (s.mine.any((v) => v.id == x.id))
            OutlinedButton.icon(
              onPressed: () => c.push('/item/${x.id}/edit'),
              icon: const Icon(Icons.edit),
              label: const Text('Редактировать'),
            ),
        ],
      ),
    );
  }
}

class ItemFormPage extends StatefulWidget {
  const ItemFormPage({super.key, this.id});
  final int? id;
  @override
  State<ItemFormPage> createState() => _ItemFormPageState();
}

class _ItemFormPageState extends State<ItemFormPage> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final desc = TextEditingController();
  final loc = TextEditingController();
  final img = TextEditingController();
  String type = 'Потерял';
  String date = DateTime.now().toIso8601String().substring(0, 10);
  bool saving = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.id != null && title.text.isEmpty) {
      final s = context.read<LostState>();
      final x = s.items.firstWhere(
        (z) => z.id == widget.id,
        orElse: () => s.mine.firstWhere((z) => z.id == widget.id),
      );
      title.text = x.title;
      desc.text = x.description;
      loc.text = x.location;
      img.text = x.imageUrl;
      type = x.type;
      date = x.date;
    }
  }

  Future<void> pickImage() async {
    final f = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (f == null || !mounted) return;
    setState(() => saving = true);
    try {
      img.text = await context.read<LostState>().repo.uploadImage(
        context.read<LostState>().token ?? 'demo-token',
        f,
      );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось загрузить фото: $e')),
        );
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(widget.id == null ? 'Новое объявление' : 'Редактирование'),
      backgroundColor: paper,
    ),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Потерял', label: Text('Потерял')),
              ButtonSegment(value: 'Нашёл', label: Text('Нашёл')),
            ],
            selected: {type},
            onSelectionChanged: (v) => setState(() => type = v.first),
          ),
          const SizedBox(height: 13),
          TextFormField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Название вещи'),
            validator:
                (v) => (v ?? '').trim().isEmpty ? 'Укажите название' : null,
          ),
          TextFormField(
            controller: desc,
            decoration: const InputDecoration(labelText: 'Описание'),
            maxLines: 3,
          ),
          TextFormField(
            controller: loc,
            decoration: const InputDecoration(labelText: 'Где это было?'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Укажите место' : null,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: saving ? null : pickImage,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Добавить фото'),
          ),
          if (img.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                img.text.startsWith('http') || img.text.startsWith('data:image')
                    ? 'Фото прикреплено'
                    : img.text,
              ),
            ),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: c,
                initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime.now().add(const Duration(days: 1)),
              );
              if (d != null)
                setState(() => date = d.toIso8601String().substring(0, 10));
            },
            icon: const Icon(Icons.calendar_month),
            label: Text('Дата: $date'),
          ),
          const SizedBox(height: 15),
          FilledButton(
            onPressed:
                saving
                    ? null
                    : () async {
                      if (!form.currentState!.validate()) return;
                      setState(() => saving = true);
                      try {
                        final x = await c.read<LostState>().saveItem(
                          id: widget.id ?? 0,
                          type: type,
                          title: title.text.trim(),
                          description: desc.text.trim(),
                          location: loc.text.trim(),
                          date: date,
                          imageUrl: img.text.trim(),
                        );
                        if (c.mounted) c.go('/item/${x.id}');
                      } catch (e) {
                        if (c.mounted)
                          ScaffoldMessenger.of(
                            c,
                          ).showSnackBar(SnackBar(content: Text('$e')));
                      }
                      if (mounted) setState(() => saving = false);
                    },
            child: Text(saving ? 'Сохраняем…' : 'Опубликовать'),
          ),
        ],
      ),
    ),
  );
}

class ClaimPage extends StatefulWidget {
  const ClaimPage({super.key, required this.itemId});
  final int itemId;
  @override
  State<ClaimPage> createState() => _ClaimPageState();
}

class _ClaimPageState extends State<ClaimPage> {
  final form = GlobalKey<FormState>(), proof = TextEditingController();
  bool sending = false;
  @override
  Widget build(BuildContext c) {
    final x = c.watch<LostState>().items.firstWhere(
      (z) => z.id == widget.itemId,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Заявка владельца'),
        backgroundColor: paper,
      ),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Докажите, что это ваша вещь',
              style: Theme.of(
                c,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 7),
            Text('Владелец увидит ваше сообщение и сможет уточнить детали.'),
            const SizedBox(height: 15),
            Card(
              child: ListTile(title: Text(x.title), subtitle: Text(x.location)),
            ),
            TextFormField(
              controller: proof,
              minLines: 4,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText:
                    'Опишите отличительные детали или приложите подтверждение',
              ),
              validator:
                  (v) =>
                      (v ?? '').trim().length < 10
                          ? 'Добавьте больше деталей (не менее 10 символов)'
                          : null,
            ),
            const SizedBox(height: 15),
            FilledButton(
              onPressed:
                  sending
                      ? null
                      : () async {
                        if (!form.currentState!.validate()) return;
                        setState(() => sending = true);
                        try {
                          final claim = await c.read<LostState>().claim(
                            widget.itemId,
                            proof.text.trim(),
                          );
                          if (c.mounted) c.go('/chat/${claim.id}');
                        } catch (e) {
                          if (c.mounted)
                            ScaffoldMessenger.of(
                              c,
                            ).showSnackBar(SnackBar(content: Text('$e')));
                        }
                        if (mounted) setState(() => sending = false);
                      },
              child: const Text('Отправить заявку'),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.claimId});
  final int claimId;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final text = TextEditingController();
  List<ChatMessage> messages = [];
  bool loading = true;
  Future<void> reload() async {
    try {
      messages = await context.read<LostState>().getMessages(widget.claimId);
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  Widget build(BuildContext c) {
    final s = c.watch<LostState>();
    final cl = s.claims.firstWhere(
      (x) => x.id == widget.claimId,
      orElse:
          () => Claim(
            id: widget.claimId,
            itemId: 0,
            message: '',
            status: 'Ожидает',
            itemTitle: 'Переписка',
          ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(cl.itemTitle), backgroundColor: paper),
      body: Column(
        children: [
          Expanded(
            child:
                loading
                    ? const Center(child: CircularProgressIndicator())
                    : messages.isEmpty
                    ? const Center(child: Text('Начните переписку'))
                    : ListView(
                      padding: const EdgeInsets.all(16),
                      children:
                          messages
                              .map(
                                (m) => Align(
                                  alignment: Alignment.centerRight,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 9),
                                    padding: const EdgeInsets.all(13),
                                    constraints: const BoxConstraints(
                                      maxWidth: 310,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xffe2eddf),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Text(m.text),
                                  ),
                                ),
                              )
                              .toList(),
                    ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: text,
                      decoration: const InputDecoration(hintText: 'Сообщение'),
                    ),
                  ),
                  IconButton(
                    onPressed: () async {
                      if (text.text.trim().isEmpty) return;
                      await s.message(widget.claimId, text.text.trim());
                      text.clear();
                      await reload();
                    },
                    icon: const Icon(Icons.send, color: forest),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MyPage extends StatefulWidget {
  const MyPage({super.key});
  @override
  State<MyPage> createState() => _MyPageState();
}

class _MyPageState extends State<MyPage> {
  bool claims = false;
  @override
  Widget build(BuildContext c) {
    final s = c.watch<LostState>();
    return AppShell(
      title: 'Мои объявления и заявки',
      index: 1,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Объявления')),
              ButtonSegment(value: true, label: Text('Заявки')),
            ],
            selected: {claims},
            onSelectionChanged: (x) => setState(() => claims = x.first),
          ),
          const SizedBox(height: 13),
          if (!claims)
            ...s.mine.map(
              (x) => Card(
                child: ListTile(
                  title: Text(x.title),
                  subtitle: Text('${x.type} · ${x.status}'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'chat') c.push('/item/${x.id}');
                      if (v == 'close') s.close(x.id);
                      if (v == 'edit') c.push('/item/${x.id}/edit');
                    },
                    itemBuilder:
                        (_) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('Редактировать'),
                          ),
                          PopupMenuItem(
                            value: 'close',
                            child: Text('Закрыть объявление'),
                          ),
                        ],
                  ),
                ),
              ),
            ),
          if (claims)
            ...s.claims.map(
              (cl) => Card(
                child: ListTile(
                  title: Text(cl.itemTitle),
                  subtitle: Text('${cl.status} · ${cl.message}'),
                  isThreeLine: true,
                  onTap: () => c.push('/chat/${cl.id}'),
                  trailing:
                      cl.status == 'Ожидает' &&
                              (s.repo is MockLostRepository ||
                                  cl.ownerId == s.userId)
                          ? IconButton(
                            tooltip: 'Принять заявку',
                            onPressed: () => s.accept(cl.id),
                            icon: const Icon(
                              Icons.check_circle_outline,
                              color: forest,
                            ),
                          )
                          : const Icon(Icons.chevron_right),
                ),
              ),
            ),
          if ((claims ? s.claims : s.mine).isEmpty)
            const Padding(
              padding: EdgeInsets.all(25),
              child: Text('Пока здесь пусто', textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = c.watch<LostState>();
    return AppShell(
      title: 'Профиль',
      index: 2,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CircleAvatar(
            radius: 38,
            backgroundColor: const Color(0xffe1ebdf),
            child: Text(
              s.userName.isEmpty ? 'C' : s.userName[0].toUpperCase(),
              style: const TextStyle(fontSize: 28, color: forest),
            ),
          ),
          const SizedBox(height: 13),
          Center(
            child: Text(s.userName, style: Theme.of(c).textTheme.titleLarge),
          ),
          const SizedBox(height: 5),
          const Center(child: Text('Студент · кампус')),
          const SizedBox(height: 20),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline, color: forest),
              title: const Text('Бюро находок кампуса'),
              subtitle: const Text(
                'Публикуйте находки и связывайтесь с владельцем через безопасную переписку.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
