import '../engine/blocks/register.dart';
import '../engine/contracts.dart';
import '../features/account/register.dart';
import '../features/catalog/register.dart';
import '../features/commerce/register.dart';

/// Every component of schema/registry.json is rendered by exactly one of these registrations.
NodeRegistry buildNodeRegistry() {
  final registry = NodeRegistry();
  registerEngineBlocks(registry);
  registerCatalogBlocks(registry);
  registerCommerceBlocks(registry);
  registerAccountBlocks(registry);
  return registry;
}
