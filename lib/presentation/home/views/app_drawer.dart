import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/entities/models.dart';
import '../../shared/widgets/app_logo.dart';
import '../../shared/widgets/menu_icons.dart';

class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.menuItems,
    required this.onSelected,
    this.onLogout,
    this.onHome,
    this.active,
    this.activeParent,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final List<MenuItem> menuItems;
  final void Function(MenuItem selected, MenuItem? parent) onSelected;
  final VoidCallback? onLogout;
  final VoidCallback? onHome;
  final MenuItem? active;
  final MenuItem? activeParent;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;

  void _select(BuildContext context, MenuItem item, [MenuItem? parent]) {
    Scaffold.of(context).closeDrawer();
    onSelected(item, parent);
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: AppColors.background,
      child: SafeArea(
        child: Column(children: [
          const ListTile(
            contentPadding: EdgeInsets.all(18),
            leading: AppLogo(size: 46),
            title: Text('PetCited Admin',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: [
                if (onHome != null)
                  ListTile(
                    leading: const Icon(Icons.home_outlined),
                    title: const Text('Home'),
                    selected: active == null,
                    onTap: () {
                      Scaffold.of(context).closeDrawer();
                      onHome!();
                    },
                  ),
                if (loading)
                  for (var index = 0; index < 5; index++)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: ColoredBox(
                          color: AppColors.primaryTint,
                          child: SizedBox(height: 36)),
                    )
                else if (error != null) ...[
                  ListTile(title: Text(error!)),
                  TextButton(
                      onPressed: onRetry, child: const Text('Try again')),
                ] else if (menuItems.isEmpty)
                  const ListTile(title: Text('No menu items available.'))
                else
                  for (final item in menuItems)
                    if (item.children.isEmpty)
                      ListTile(
                        leading: Icon(menuIconFor(item)),
                        title: Text(item.name),
                        selected:
                            identical(item, active) && activeParent == null,
                        onTap: () => _select(context, item),
                      )
                    else
                      ExpansionTile(
                        key: ValueKey((item.code, activeParent?.code)),
                        initiallyExpanded: identical(item, activeParent),
                        leading: Icon(menuIconFor(item)),
                        title: Text(item.name),
                        children: [
                          for (final child in item.children)
                            ListTile(
                              contentPadding: const EdgeInsetsDirectional.only(
                                  start: 30, end: 16),
                              leading: Icon(
                                  menuIconFor(child, isSubmenu: true),
                                  size: 20),
                              title: Text(child.name),
                              selected: identical(child, active) &&
                                  identical(item, activeParent),
                              onTap: () => _select(context, child, item),
                            ),
                        ],
                      ),
              ],
            ),
          ),
          if (onLogout != null)
            ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Logout'),
                onTap: onLogout),
        ]),
      ),
    );
  }
}
