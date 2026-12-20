import 'package:animabot/l10n/AppLocalization.dart';
// ignore_for_file: file_names

import 'package:flutter/material.dart';

import '../../../../core/bridge/ProxyCoreRuntimeBridge.dart';
import '../../../../core/proxy/generated/CoreProxyClients.g.dart';
import '../../../../core/proxy/generated/CoreProxyModels.g.dart' as core_proxy;
import '../../../common/components/PageActivityMixin.dart';
import '../components/ExtensionTopBar.dart';
import '../components/StoreDetailKit.dart';
import '../components/StoreOfficialExtensionRow.dart';
import '../components/StoreVisuals.dart';
import '../model/ExtensionCatalogController.dart';

/// Extensions bundled with the application and available to install offline.
class OfficialExtensionsScreen extends StatefulWidget {
  const OfficialExtensionsScreen({
    super.key,
    GeneratedCoreProxyClients? clients,
  }) : clients =
           clients ?? const GeneratedCoreProxyClients(ProxyCoreRuntimeBridge());

  final GeneratedCoreProxyClients clients;

  @override
  State<OfficialExtensionsScreen> createState() =>
      _OfficialExtensionsScreenState();
}

class _OfficialExtensionsScreenState extends State<OfficialExtensionsScreen>
    with PageActivityMixin<OfficialExtensionsScreen> {
  late final ExtensionCatalogController _controller =
      ExtensionCatalogController.of(widget.clients);

  // Retain candidates as they are installed so rows keep their place.
  final List<core_proxy.ExtensionCatalogCandidate> _candidates = [];

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void onPageActivityChanged(bool active) {
    if (active) {
      _controller.attach();
    } else {
      _controller.detach();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    if (isPageActive) _controller.detach();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    for (final candidate
        in _controller.snapshot?.bundledAvailable ??
            const <core_proxy.ExtensionCatalogCandidate>[]) {
      if (!_candidates.any(
        (item) => item.kind == candidate.kind && item.id == candidate.id,
      )) {
        _candidates.add(candidate);
      }
    }
    return ExtensionTopBar(
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final padding = storeSliverPadding(
              constraints.maxWidth,
              gutter: constraints.maxWidth < 600 ? 12 : 24,
              top: 8,
              bottom: 40,
            );
            return CustomScrollView(
              slivers: <Widget>[
                SliverPadding(
                  padding: padding.copyWith(bottom: 0),
                  sliver: SliverToBoxAdapter(
                    child: StoreSectionHeader(
                      title: context.l10n.officialExtensionsTitle,
                      count: _candidates.length,
                      subtitle: context.l10n.officialExtensionsSubtitle,
                    ),
                  ),
                ),
                if (_controller.loading && _controller.snapshot == null)
                  SliverPadding(
                    padding: padding,
                    sliver: const SliverToBoxAdapter(
                      child: _OfficialListSkeleton(),
                    ),
                  )
                else if (_controller.error != null &&
                    _controller.snapshot == null)
                  SliverPadding(
                    padding: padding,
                    sliver: SliverToBoxAdapter(
                      child: StoreNoticeCard(
                        icon: Icons.error_outline_rounded,
                        tone: StoreNoticeTone.error,
                        title: context.l10n.uiOfficialExtensionsScreenTitle,
                        message: _controller.error,
                        action: TextButton(
                          onPressed: _controller.refresh,
                          child: Text(context.l10n.retry),
                        ),
                      ),
                    ),
                  )
                else if (_candidates.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(context.l10n.uiOfficialExtensionsScreenChild),
                    ),
                  )
                else
                  SliverPadding(
                    padding: padding,
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 520,
                        mainAxisExtent: 88 * storeTextScale(context),
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 4,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => StoreOfficialExtensionRow(
                          candidate: _candidates[index],
                          controller: _controller,
                        ),
                        childCount: _candidates.length,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _OfficialListSkeleton extends StatelessWidget {
  const _OfficialListSkeleton();

  @override
  Widget build(BuildContext context) {
    return StoreShimmer(
      child: Column(
        children: <Widget>[
          for (var index = 0; index < 6; index += 1)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              child: Row(
                children: <Widget>[
                  StoreSkeletonBox(width: 44, height: 44, radius: 13),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        StoreSkeletonBox(width: 160, height: 14),
                        SizedBox(height: 8),
                        StoreSkeletonBox(width: 220, height: 12),
                      ],
                    ),
                  ),
                  SizedBox(width: 14),
                  StoreSkeletonBox(width: 72, height: 32, radius: 16),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
