import 'package:e1547/lux/data/colour.dart';
import 'package:e1547/lux/widget/colour_scope.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class PostList extends StatelessWidget {
  const PostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) => PullToRefresh.noted(
      onRefresh: () async {
        final List<int>? before = query.state.data?.pages.firstOrNull;
        await query.invalidate();
        if (query.state.isError) return const RefreshNote('Failed to refresh');
        if (before != null &&
            listEquals(before, query.state.data?.pages.firstOrNull)) {
          return const RefreshNote('Up to date');
        }
        return null;
      },
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverPadding(
            padding: defaultActionListPadding,
            sliver: SliverPostList(displayType: displayType),
          ),
        ],
      ),
    ),
  );
}

class SliverPostList extends StatelessWidget {
  const SliverPostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) {
      // Lux1547 v4: with the colour filter on, loaded pages are
      // re-sorted so the posts closest to the picked colour come
      // first. Sorting is per loaded page and never hides a post.
      final scope = ColourSortScope.maybeOf(context);
      Widget sliver(PagingState<int, Post> paging) => switch (displayType ??
          context.watch<PostDisplayController?>()?.value ??
          PostDisplayType.grid) {
        PostDisplayType.grid => PostGridSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
        PostDisplayType.comic => PostComicSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
        PostDisplayType.timeline => PostTimelineSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
      };
      if (scope == null) return sliver(state.paging);
      return ListenableBuilder(
        listenable: scope.service,
        builder: (context, child) {
          final paging = state.paging;
          final pages = paging.pages;
          if (pages == null) return sliver(paging);
          scope.service.ensure(pages.expand((page) => page));
          return sliver(
            paging.copyWith(
              pages: [
                for (final page in pages)
                  sortByColour(
                    page,
                    (post) => scope.service.colourOf(post.id),
                    scope.target,
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}

class PostGridSliver extends StatelessWidget {
  const PostGridSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  @override
  Widget build(BuildContext context) {
    PagedChildBuilderDelegate<Post> buildBuilderDelegate(
      ItemWidgetBuilder<Post> itemBuilder,
    ) => defaultPagedChildBuilderDelegate<Post>(
      onRetry: fetchNextPage,
      onEmpty: const Text('No posts'),
      onError: const Text('Failed to load posts'),
      onEnd: const Text('No more posts'),
      itemBuilder: itemBuilder,
    );

    Widget itemBuilder(context, item, index) => ImageCacheSizeProvider(
      size: TileLayout.of(context).tileSize * 2,
      child: PostTile(post: item),
    );

    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) =>
          switch (TileLayout.of(context).stagger) {
            GridQuilt.square => PagedSliverGrid<int, Post>(
              showNewPageErrorIndicatorAsGridChild: false,
              showNewPageProgressIndicatorAsGridChild: false,
              showNoMoreItemsIndicatorAsGridChild: false,
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: buildBuilderDelegate(itemBuilder),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: TileLayout.of(context).crossAxisCount,
                childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
              ),
            ),
            GridQuilt.vertical => PagedSliverMasonryGrid<int, Post>.count(
              showNewPageErrorIndicatorAsGridChild: false,
              showNewPageProgressIndicatorAsGridChild: false,
              showNoMoreItemsIndicatorAsGridChild: false,
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: buildBuilderDelegate(
                (context, item, index) => AspectRatio(
                  aspectRatio: item.aspectRatio.clamp(0.5, 2.0),
                  child: itemBuilder(context, item, index),
                ),
              ),
              crossAxisCount: TileLayout.of(context).crossAxisCount,
            ),
          },
    );
  }
}

class PostComicSliver extends StatelessWidget {
  const PostComicSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  @override
  Widget build(BuildContext context) {
    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverList(
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onEmpty: const Text('No posts'),
          onError: const Text('Failed to load posts'),
          onEnd: const Text('No more posts'),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostComicTile(post: item),
            ),
          ),
        ),
      ),
    );
  }
}

class PostTimelineSliver extends StatelessWidget {
  const PostTimelineSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  @override
  Widget build(BuildContext context) {
    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverList(
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onEmpty: const Text('No posts'),
          onError: const Text('Failed to load posts'),
          onEnd: const Text('No more posts'),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostFeedTile(post: item),
            ),
          ),
        ),
      ),
    );
  }
}
