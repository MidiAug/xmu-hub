import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/app/app_checkbox.dart';
import 'package:xmu_hub/app/app_dialogs.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/auth/auth_controller.dart';
import 'package:xmu_hub/features/auth/auth_repository.dart';

Future<void> showLoginDialog(BuildContext context) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final touch = AppMobileUi.useTouchChrome(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.4),
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, _) {
      if (!touch) {
        return const AppDialogFrame(maxWidth: 400, child: LoginDialog());
      }
      // On touch devices with autofocus, position directly in the upper-center
      // safe area and follow viewInsets 1:1 (removing Dialog's 100ms
      // AnimatedPadding lag) so the card never drops down then yanks upward.
      final viewInsets = MediaQuery.viewInsetsOf(dialogContext).bottom;
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: viewInsets),
          child: Align(
            alignment: const Alignment(0, -0.22),
            child: MediaQuery.removeViewInsets(
              context: dialogContext,
              removeBottom: true,
              child: const AppDialogFrame(
                maxWidth: 400,
                insetPadding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: LoginDialog(),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, animation, _, child) {
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class LoginDialog extends ConsumerStatefulWidget {
  const LoginDialog({super.key});

  @override
  ConsumerState<LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends ConsumerState<LoginDialog> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscure = true;
  bool _submitting = false;
  bool _rememberPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  Future<void> _prefill() async {
    final repo = ref.read(authRepositoryProvider);
    final last = await repo.lastUsername();
    final saved = await repo.savedPassword();
    final remember = await repo.remembersPassword();
    if (!mounted) return;
    setState(() => _rememberPassword = remember);
    if (last != null && last.isNotEmpty) {
      _userCtrl.text = last;
    }
    if (remember && saved != null && saved.isNotEmpty) {
      _passCtrl.text = saved;
    }
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .signIn(
            username: _userCtrl.text.trim(),
            password: _passCtrl.text,
            rememberPassword: _rememberPassword,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is AuthException ? e.message : '登录失败，请检查网络后重试',
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final loading = _submitting;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AppServiceSymbol(icon: AppIcons.rollcall, size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '登录',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.3,
                        color: p.ink,
                      ),
                    ),
                  ),
                  const AppSheetCloseButton(tooltip: '关闭'),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '使用学号与统一身份认证密码',
                style: TextStyle(fontSize: 13, height: 1.35, color: p.muted),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _userCtrl,
                enabled: !loading,
                autofocus: true,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'\s')),
                ],
                decoration: InputDecoration(
                  fillColor: p.insetSurface,
                  labelText: '学号',
                  hintText: '输入学号',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return '请输入学号';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passCtrl,
                enabled: !loading,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: '密码',
                  hintText: '输入密码',
                  fillColor: p.insetSurface,
                  suffixIcon: AppIconButton(
                    tooltip: _obscure ? '显示密码' : '隐藏密码',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure ? AppIcons.visible : AppIcons.hidden,
                      size: 20,
                    ),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return '请输入密码';
                  return null;
                },
              ),
              AppCheckboxRow(
                label: '记住密码',
                value: _rememberPassword,
                onChanged: loading
                    ? null
                    : (value) => setState(() => _rememberPassword = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.sm + 2,
                    vertical: AppSpace.sm,
                  ),
                  decoration: BoxDecoration(
                    color: p.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.dangerRim),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(AppIcons.error, size: 16, color: p.danger),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: p.danger,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              AppButton(label: '登录', busy: loading, onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
