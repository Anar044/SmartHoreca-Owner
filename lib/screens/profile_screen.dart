import 'package:flutter/material.dart';
import '../core/owner_state.dart';
import '../core/owner_theme.dart';
import '../core/owner_l10n.dart';
import '../ui/owner_components.dart';
import '../core/owner_backend.dart';
import '../core/owner_brand_text.dart';
import '../core/owner_push_service.dart';
import 'change_password_screen.dart';

class OwnerProfileScreen extends StatefulWidget {
  const OwnerProfileScreen({super.key});

  @override
  State<OwnerProfileScreen> createState() => _OwnerProfileScreenState();
}

class _OwnerProfileScreenState extends State<OwnerProfileScreen> {
  bool _signingOut = false;

  Future<void> _signOut() async {
    if (_signingOut) return;
    final state = OwnerScope.of(context);
    setState(() => _signingOut = true);
    try {
      await state.signOut();
      if (!mounted) return;
      // Remove all app detail routes, including old profile/order routes.
      // Returning to the root guarantees the real sign-in UI is visible.
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (_) {
      if (!mounted) return;
      if (state.stage == OwnerStage.signIn) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(OwnerL10n.tr(
            state.language, 'Не удалось выйти. Повторите попытку.')),
        ));
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = OwnerScope.of(context);
    String tr(String value) => OwnerL10n.tr(state.language, value);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Профиль'))),
      body: OwnerScreenFrame(children: [
        OwnerCard(child: Row(children: [
          CircleAvatar(
            radius: 27,
            backgroundColor: OwnerPalette.accent(context),
            child: Icon(Icons.person_outline, color: Theme.of(context).colorScheme.onPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(state.live ? (OwnerBackend.client.auth.currentUser?.email ?? state.workspaceName) : tr('Владелец ресторана'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(state.live ? state.workspaceName : tr('Настройки владельца'),
              style: const TextStyle(fontSize: 11)),
          ])),
        ])),
        if (state.live) ...[
          const SizedBox(height: 12),
          OwnerCard(
            onTap: () {
              Navigator.of(context).popUntil((route) => route.isFirst);
              state.showWorkspaceSwitcher();
            },
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.swap_horiz),
              title: Text(tr('Сменить организацию')),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
          const SizedBox(height: 12),
          OwnerCard(
            onTap: () async {
              final changed = await Navigator.push<bool>(context,
                MaterialPageRoute<bool>(
                  builder: (_) => const OwnerChangePasswordScreen()));
              if (changed != true || !context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(tr('Пароль изменён.')),
              ));
            },
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: Text(tr('Изменить пароль')),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
        ],
        const SizedBox(height: 12),
        OwnerCard(
          onTap: () {
            Navigator.pop(context);
            state.showRestaurants();
          },
          child: ListTile(contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.store_outlined),
            title: Text(tr('Мои рестораны')),
            trailing: Text('${state.selectedRestaurants.length}'),
          ),
        ),
        const SizedBox(height: 12),
        OwnerHeading(tr('Тема оформления')),
        const SizedBox(height: 9),
        OwnerCard(child: RadioGroup<ThemeMode>(
          groupValue: state.themeMode,
          onChanged: (value) { if (value != null) state.setTheme(value); },
          child: Column(children: [
            for (final row in const [
              (ThemeMode.light, 'Светлая', Icons.light_mode_outlined),
              (ThemeMode.dark, 'Тёмная', Icons.dark_mode_outlined),
              (ThemeMode.system, 'Автоматически', Icons.settings_brightness_outlined),
            ])
              RadioListTile<ThemeMode>(
                value: row.$1,
                title: Text(tr(row.$2)),
                secondary: Icon(row.$3),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
          ]),
        )),
        const SizedBox(height: 13),
        OwnerHeading(tr('Язык интерфейса')),
        const SizedBox(height: 8),
        OwnerCard(child: RadioGroup<String>(
          groupValue: state.language,
          onChanged: (value) {
            if (value != null) {
              // Change language without a persistent floating snackbar that
              // covers bottom navigation and check details.
              ScaffoldMessenger.of(context).removeCurrentSnackBar();
              state.setLanguage(value);
            }
          },
          child: Column(children: [
            for (final value in ['Русский', 'Azərbaycan', 'English'])
              RadioListTile<String>(
                value: value,
                title: Text(value),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
          ]),
        )),
        const SizedBox(height: 12),
        OwnerCard(
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const OwnerNotificationsScreen())),
          child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.notifications_outlined), title: Text(tr('Уведомления')), trailing: const Icon(Icons.chevron_right)),
        ),
        const SizedBox(height: 15),
        OutlinedButton.icon(
          onPressed: _signingOut ? null : _signOut,
          icon: _signingOut
            ? const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.logout),
          label: Text(tr(_signingOut ? 'Выход...' : 'Выйти')),
        ),
      ]),
    );
  }
}

class OwnerNotificationsScreen extends StatefulWidget {
  const OwnerNotificationsScreen({super.key});

  @override
  State<OwnerNotificationsScreen> createState() => _OwnerNotificationsScreenState();
}

class _OwnerNotificationsScreenState extends State<OwnerNotificationsScreen> {
  bool cash = true;
  bool sales = true;
  bool pushEnabled=false;
  bool pushBusy=false;
  String? pushStatus;
  Set<String> selectedKinds=OwnerPushService.kinds.toSet();

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final workspace=OwnerScope.of(context).workspaceId;
      final enabled=await OwnerPushService.isEnabled();
      final kinds=workspace==null
        ?OwnerPushService.kinds.toSet()
        :await OwnerPushService.selectedKinds(workspace);
      if (mounted) {
        setState((){
          pushEnabled=enabled;
          selectedKinds=kinds;
        });
      }
    });
  }

  Future<void> _togglePush(bool enabled) async {
    final state=OwnerScope.of(context);
    if(state.workspaceId==null)return;
    setState((){pushBusy=true;pushStatus=null;});
    try{
      if(enabled){
        await OwnerPushService.enable(
          state.workspaceId!,state.pushRestaurantIds);
      }else{
        await OwnerPushService.disable();
      }
      if(!mounted)return;
      setState((){
        pushEnabled=enabled;
        pushStatus=enabled
          ?'Push включён для всех доступных ресторанов.'
          :'Push-уведомления отключены на этом телефоне.';
      });
    }catch(e){
      if(!mounted)return;
      setState((){
        pushStatus=e is OwnerApiException
          ?(e.code == 'PUSH_PERMISSION_DENIED'
            ? 'Разрешите уведомления в настройках телефона.'
            : 'Не удалось изменить настройки уведомлений.')
          :'Не удалось изменить настройки уведомлений.';
      });
    }finally{
      if(mounted)setState(()=>pushBusy=false);
    }
  }

  Future<void> _checkPushConnection() async {
    final state = OwnerScope.of(context);
    final workspace = state.workspaceId;
    if (workspace == null) return;
    setState(() { pushBusy = true; pushStatus = null; });
    try {
      final message = await OwnerPushService.checkConnection(
        workspace, state.pushRestaurantIds,
      );
      if (mounted) setState(() => pushStatus = ownerBrandText(message));
    } catch (e) {
      if (mounted) {
        setState(() => pushStatus = ownerErrorMessage(e,
          'Проверка push не удалась. Проверьте соединение с сервером.'));
      }
    } finally {
      if (mounted) setState(() => pushBusy = false);
    }
  }

  Future<void> _toggleKind(String kind,bool checked) async {
    final state=OwnerScope.of(context);
    final workspace=state.workspaceId;
    if(workspace==null)return;
    final next={...selectedKinds};
    if(checked){next.add(kind);}else{next.remove(kind);}
    setState((){pushBusy=true;pushStatus=null;});
    try{
      await OwnerPushService.updateKinds(
        workspace,state.pushRestaurantIds,next);
      if(!mounted)return;
      setState((){
        selectedKinds=next;
        if(next.isEmpty)pushEnabled=false;
        pushStatus=next.isEmpty
          ?'Все уведомления отключены на этом телефоне.'
          :pushEnabled
            ?'Настройки уведомлений сохранены на сервере.'
            :'Выбор сохранён. Push пока выключен.';
      });
    }catch(e){
      if(!mounted)return;
      setState((){
        pushStatus=e is OwnerApiException
          ?(e.code == 'PUSH_PERMISSION_DENIED'
            ? 'Разрешите уведомления в настройках телефона.'
            : 'Не удалось сохранить выбранные события.')
          :'Не удалось сохранить выбранные события.';
      });
    }finally{
      if(mounted)setState(()=>pushBusy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state=OwnerScope.of(context);
    String tr(String value)=>OwnerL10n.tr(state.language,value);
    if(state.live){
      return Scaffold(
        appBar:AppBar(title:Text(tr('Уведомления'))),
        body:OwnerScreenFrame(children:[
          const OwnerHeading('События касс',
            caption:'Push на экран телефона, включая закрытое приложение'),
          const SizedBox(height:12),
          OwnerCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,
            children:[
              SwitchListTile(
                contentPadding:EdgeInsets.zero,
                title:Text(tr('Уведомления SH Owner')),
                subtitle:Text(OwnerPushService.configured
                  ?'${tr('Доступно ресторанов')}: ${state.pushRestaurantIds.length}'
                  :tr('Уведомления временно недоступны')),
                value:pushEnabled,
                onChanged:pushBusy||!OwnerPushService.configured
                  ?null:_togglePush,
              ),
              // Subscription diagnostics are safe for release builds:
              // the API returns only status, never a device token or secret.
              OutlinedButton.icon(
                onPressed: pushBusy || !OwnerPushService.configured
                  ? null : _checkPushConnection,
                icon: const Icon(Icons.verified_outlined, size: 18),
                label: Text(tr('Проверить подключение push')),
              ),
              if(pushBusy)const LinearProgressIndicator(),
              if(pushStatus!=null)...[
                const SizedBox(height:8),
                Text(tr(pushStatus!),style:TextStyle(fontSize:12,
                  color:OwnerPalette.muted(context))),
              ],
              const SizedBox(height:8),
              const Divider(),
              Text(tr('Какие события отправляются'),
                style:const TextStyle(fontWeight:FontWeight.bold)),
              const SizedBox(height:8),
              for(final event in const [
                ('DISCOUNT_APPLIED','Применена скидка'),
                ('DISCOUNT_REMOVED','Удалена скидка'),
                ('PRECHECK_CANCELLED','Отменён пречек'),
                ('ITEM_REMOVED','Удалено напечатанное блюдо'),
                ('RECEIPT_STORNO','Сторнирован чек'),
                ('SURCHARGE_APPLIED','Добавлена наценка'),
                ('SURCHARGE_REMOVED','Удалена наценка'),
              ])
                CheckboxListTile(
                  dense:true,
                  contentPadding:EdgeInsets.zero,
                  controlAffinity:ListTileControlAffinity.leading,
                  title:Text(tr(event.$2)),
                  subtitle:Text(tr(selectedKinds.contains(event.$1)
                    ?'Получать уведомления'
                    :'Не уведомлять')),
                  value:selectedKinds.contains(event.$1),
                  onChanged:pushBusy?null:(value)=>
                    _toggleKind(event.$1,value==true),
                ),
              const SizedBox(height:8),
              Text(tr('Выберите события, о которых хотите получать уведомления.'),
                style:TextStyle(fontSize:11,
                  color:OwnerPalette.muted(context))),
            ],
          )),

        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Уведомления'), actions: [
        IconButton(
          tooltip: 'Настройки',
          onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true,
            builder: (ctx) => StatefulBuilder(builder: (ctx, setSheetState) {
              return SafeArea(child: Padding(padding: const EdgeInsets.all(18),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Подписки на уведомления', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  SwitchListTile(title: const Text('Кассовые смены'), value: cash,
                    onChanged: (v) { setState(() => cash = v); setSheetState(() {}); }),
                  SwitchListTile(title: const Text('Продажи'), value: sales,
                    onChanged: (v) { setState(() => sales = v); setSheetState(() {}); }),
                  Text('Демо: переключатели пока не подключены к push-серверу.',
                    style: TextStyle(fontSize: 11, color: OwnerPalette.muted(ctx))),
                ]),
              ));
            }),
          ),
          icon: const Icon(Icons.tune),
        ),
      ]),
      body: OwnerScreenFrame(children: [
        const OwnerHeading('Последние события', caption: 'Push-уведомления подключим после серверной интеграции'),
        const SizedBox(height: 12),
        for (final e in const [
          (Icons.trending_down, 'Снижение выручки', 'Jelly Park • на 25% ниже вчерашнего дня'),
          (Icons.wallet, 'Смена закрыта', 'Касса 1 • Ресторан Баку'),
        ]) ...[
          OwnerCard(
            onTap: () => showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(e.$2),
                content: Text('${e.$3}\n\nДемо события. Данные не получены из API.'),
                actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Закрыть'))],
              ),
            ),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(e.$1, color: OwnerPalette.accent(context)),
              title: Text(e.$2),
              subtitle: Text(e.$3, style: TextStyle(color: OwnerPalette.muted(context), fontSize: 12)),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ]),
    );
  }
}
