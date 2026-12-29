import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/recipe_repository.dart';
import '../domain/recipe.dart';

class RecipesScreen extends ConsumerWidget {
  const RecipesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipes = ref.watch(recipesProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;

    return Scaffold(
      appBar: AppBar(title: const Text('Recipes')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
        onPressed: () => context.push(Routes.recipeForm),
        icon: const Icon(Icons.add),
        label: const Text('Recipe'),
      )
          : null,
      body: recipes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load recipes.\n$e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.menu_book_outlined, size: 48),
                  SizedBox(height: 12),
                  Text('No recipes yet.'),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: list.length,
            itemBuilder: (_, i) => _RecipeCard(
              recipe: list[i],
              onTap: canWrite
                  ? () => context.push(Routes.recipeForm, extra: list[i])
                  : null,
            ),
          );
        },
      ),
    );
  }
}

class _RecipeCard extends StatelessWidget {
  const _RecipeCard({required this.recipe, this.onTap});
  final Recipe recipe;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Opacity(
      opacity: r.active ? 1 : 0.55,
      child: Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 12),
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      child: const Icon(Icons.menu_book_outlined),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.name,
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          Text('Makes ${r.outputItemName} (${r.outputUnit})',
                              style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    if (!r.active)
                      Text('Inactive', style: theme.textTheme.labelMedium),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final i in r.ingredients)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          i.itemName,
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSecondaryContainer),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}