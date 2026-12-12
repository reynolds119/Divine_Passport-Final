import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;
import 'package:url_launcher/url_launcher.dart';

import '../core/auth_service.dart';
import '../core/chime.dart';
import '../core/firebase_messaging_service.dart';
import '../core/live_stream_settings.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/utils.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/inspiration_slider.dart';
import '../widgets/printed_scripture_card.dart';
import '../widgets/top_header.dart';

const _whatsappChannelUrl =
    'https://whatsapp.com/channel/0029VbBfA3FJkK7GXAWoFr0R';
const _youtubeChannelUrl = 'https://www.youtube.com/@pfmmi';
const _instagramUrl = 'https://www.instagram.com/pfmmi/';
const _facebookUrl = 'https://www.facebook.com/pfmm.int';

/// "Today": claims and shows the member's current scripture, with save-for-later and feedback.
class HomeScreen extends StatefulWidget {
  final bool active;
  final ValueChanged<int>? onNavigate;
  const HomeScreen({super.key, required this.active, this.onNavigate});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Delivery? _cur;
  List<FeedbackItem> _feedback = [];
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  bool _sending = false;
  bool _reflectionExpanded = false;
  bool _loadingLiveStream = true;
  bool _loadingLiveStreamRequest = false;
  LiveStreamSettings _liveStreamSettings = LiveStreamSettings.hidden;
  String? _liveStreamError;
  Timer? _liveStreamPollTimer;
  Timer? _scriptureRefreshDebounce;
  RealtimeChannel? _scriptureChannel;
  String? _subscribedUserId;
  Future<void>? _scriptureRefreshFuture;
  bool _scriptureRefreshQueued = false;
  bool _scriptureRefreshShowLoading = false;
  bool _scriptureRefreshAnnounceNew = false;
  bool _scriptureRefreshPending = false;
  bool _realtimeWarningShown = false;
  late int _lastPushRefreshEvent;
  final _fb = TextEditingController();

  Future<void> _openLiveStream() async {
    if (!_liveStreamSettings.canWatch) return;
    final uri = Uri.parse(_liveStreamSettings.youtubeUrl);
    try {
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        toast(
            context, 'Could not open the YouTube livestream.', ToastType.error);
      }
    } catch (e) {
      if (mounted) toast(context, toAppError(e).message, ToastType.error);
    }
  }

  Future<void> _openChannel(String url, String name) async {
    var launched = false;
    try {
      launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!launched && mounted) {
      toast(context, 'Could not open $name.', ToastType.error);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastPushRefreshEvent =
        FirebaseMessagingService.scriptureRefreshEvents.value;
    FirebaseMessagingService.scriptureRefreshEvents
        .addListener(_onPushScriptureRefresh);
    unawaited(_loadLiveStreamSettings());
    _liveStreamPollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (widget.active) unawaited(_loadLiveStreamSettings());
    });
    _initialLoad();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = SessionScope.of(context).profile?.userId;
    if (userId != _subscribedUserId) {
      _subscribeToScriptureChanges(userId);
    }
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      unawaited(_loadLiveStreamSettings());
      if (_scriptureRefreshPending) {
        _scriptureRefreshPending = false;
        unawaited(_refreshScriptureFeed(announceNew: true));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FirebaseMessagingService.scriptureRefreshEvents
        .removeListener(_onPushScriptureRefresh);
    _liveStreamPollTimer?.cancel();
    _scriptureRefreshDebounce?.cancel();
    _removeScriptureChannel();
    _fb.dispose();
    super.dispose();
  }

  void _onPushScriptureRefresh() {
    final event = FirebaseMessagingService.scriptureRefreshEvents.value;
    if (event == _lastPushRefreshEvent) return;
    _lastPushRefreshEvent = event;
    if (!widget.active) {
      _scriptureRefreshPending = true;
      return;
    }
    unawaited(_refreshScriptureFeed(announceNew: true));
  }

  void _subscribeToScriptureChanges(String? userId) {
    _removeScriptureChannel();
    _subscribedUserId = userId;
    _realtimeWarningShown = false;
    if (userId == null) return;

    final channel = supabase.channel('scripture-feed-$userId');
    _scriptureChannel = channel;
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'deliveries',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (_) => _scheduleScriptureRefresh(channel),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'scriptures',
          callback: (payload) {
            if (payload.newRecord['id'] == _cur?.scriptureId) {
              _scheduleScriptureRefresh(channel);
            }
          },
        )
        .subscribe((status, _) {
      if (!mounted || !identical(_scriptureChannel, channel)) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        _realtimeWarningShown = false;
      } else if ((status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) &&
          !_realtimeWarningShown) {
        _realtimeWarningShown = true;
        if (widget.active) {
          toast(
            context,
            'Automatic scripture updates are unavailable. Pull to refresh or reopen the app.',
            ToastType.error,
          );
        }
      }
    });
  }

  void _scheduleScriptureRefresh(RealtimeChannel channel) {
    if (!mounted || !identical(_scriptureChannel, channel)) return;
    if (!widget.active) {
      _scriptureRefreshPending = true;
      return;
    }
    _scriptureRefreshDebounce?.cancel();
    _scriptureRefreshDebounce = Timer(const Duration(milliseconds: 300), () {
      _scriptureRefreshDebounce = null;
      if (mounted && identical(_scriptureChannel, channel)) {
        unawaited(_refreshScriptureFeed(announceNew: true));
      }
    });
  }

  void _removeScriptureChannel() {
    final channel = _scriptureChannel;
    _scriptureChannel = null;
    if (channel != null) unawaited(_removeChannel(channel));
  }

  Future<void> _removeChannel(RealtimeChannel channel) async {
    try {
      await supabase.removeChannel(channel);
    } on Exception catch (error) {
      debugPrint('Could not remove scripture realtime channel: $error');
    }
  }

  Future<void> _loadLiveStreamSettings() async {
    if (_loadingLiveStreamRequest) return;
    _loadingLiveStreamRequest = true;
    try {
      final row = await supabase
          .from('live_stream_settings')
          .select('title,youtube_url,is_live')
          .eq('singleton', true)
          .maybeSingle();
      if (!mounted) return;

      final settings = LiveStreamSettings.fromRow(row);
      setState(() {
        _liveStreamSettings = settings;
        _liveStreamError = null;
        _loadingLiveStream = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _liveStreamError = toAppError(e).message;
          _loadingLiveStream = false;
        });
      }
    } finally {
      _loadingLiveStreamRequest = false;
    }
  }

  /// claim_scripture() answers with one row of NULLs (not no rows) while nothing has been broadcast, so check `id`.
  Future<Delivery?> _loadCurrent() async {
    final claimed = await supabase.rpc('claim_scripture');
    final row =
        claimed is List ? (claimed.isEmpty ? null : claimed.first) : claimed;
    if (row is! Map || row['id'] == null) return null;
    final s = await supabase
        .from('scriptures')
        .select('reference,body,note')
        .eq('id', row['scripture_id'])
        .maybeSingle();
    if (s == null) return null;
    return Delivery(
      id: row['id'] as String,
      scriptureId: row['scripture_id'] as String,
      deliveredAt: parseDate(row['delivered_at']) ?? DateTime.now(),
      saved: row['saved'] == true,
      source: row['source'] as String?,
      topic: row['topic'] as String?,
      reference: s['reference'] as String? ?? '',
      body: s['body'] as String? ?? '',
      note: s['note'] as String?,
    );
  }

  Future<void> _initialLoad() async {
    await _refreshScriptureFeed(showLoading: true);
  }

  Future<void> _refreshScriptureFeed({
    bool showLoading = false,
    bool announceNew = false,
  }) {
    _scriptureRefreshQueued = true;
    _scriptureRefreshShowLoading |= showLoading;
    _scriptureRefreshAnnounceNew |= announceNew;

    final currentRefresh = _scriptureRefreshFuture;
    if (currentRefresh != null) return currentRefresh;

    final refresh = _drainScriptureRefreshes();
    _scriptureRefreshFuture = refresh;
    return refresh.whenComplete(() {
      if (identical(_scriptureRefreshFuture, refresh)) {
        _scriptureRefreshFuture = null;
      }
      if (_scriptureRefreshQueued && mounted) {
        unawaited(_refreshScriptureFeed());
      }
    });
  }

  Future<void> _drainScriptureRefreshes() async {
    while (_scriptureRefreshQueued && mounted) {
      _scriptureRefreshQueued = false;
      final showLoading = _scriptureRefreshShowLoading;
      final announceNew = _scriptureRefreshAnnounceNew;
      _scriptureRefreshShowLoading = false;
      _scriptureRefreshAnnounceNew = false;

      if (showLoading) {
        setState(() {
          _loading = true;
          _failed = false;
        });
      }

      final previousId = _cur?.id;
      try {
        final delivery = await _loadCurrent();
        if (!mounted) return;

        final isNewDelivery = delivery != null && delivery.id != previousId;
        setState(() {
          _cur = delivery;
          _loading = false;
          _failed = false;
          if (delivery == null) _feedback = [];
        });
        if (delivery != null && isNewDelivery) {
          if (announceNew) {
            toast(context, 'A new scripture has arrived', ToastType.success);
          }
          Chime.play();
          await _loadFeedback();
        }
      } catch (error) {
        if (!mounted) return;
        if (showLoading || announceNew) {
          toast(context, toAppError(error).message, ToastType.error);
        }
        setState(() {
          _loading = false;
          if (showLoading) _failed = true;
        });
      }
    }
  }

  /// An app can stay open for days: pick up a newly broadcast scripture when the member returns to it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_loadLiveStreamSettings());
    await _refreshScriptureFeed(announceNew: true);
  }

  Future<void> _loadFeedback() async {
    final d = _cur;
    if (d == null) return;
    try {
      final rows = await supabase
          .from('feedback')
          .select('message,created_at')
          .eq('delivery_id', d.id)
          .order('created_at', ascending: true);
      if (!mounted) return;
      setState(() => _feedback = [
            for (final r in rows)
              FeedbackItem(r['message'] as String, parseDate(r['created_at']))
          ]);
    } catch (e) {
      if (mounted) toast(context, toAppError(e).message, ToastType.error);
    }
  }

  Future<void> _toggleSave(Profile p) async {
    final d = _cur!;
    final next = !d.saved;
    setState(() => _saving = true);
    try {
      await supabase
          .from('deliveries')
          .update({'saved': next})
          .eq('id', d.id)
          .eq('user_id', p.userId);
      d.saved = next;
      if (mounted) {
        toast(context, next ? 'Saved to your profile' : 'Removed',
            ToastType.success);
      }
    } catch (e) {
      if (mounted) toast(context, toAppError(e).message, ToastType.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendFeedback(Profile p) async {
    final message = _fb.text.trim();
    if (message.isEmpty) return;
    setState(() => _sending = true);
    try {
      await supabase.from('feedback').insert(
          {'delivery_id': _cur!.id, 'user_id': p.userId, 'message': message});
      _fb.clear();
      if (mounted) toast(context, 'Feedback sent', ToastType.success);
      await _loadFeedback();
    } catch (e) {
      if (mounted) toast(context, toAppError(e).message, ToastType.error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SessionScope.of(context).profile;
    if (p == null) return const SizedBox.shrink();
    return Column(children: [
      _homeHeader(p),
      Expanded(
        child: PageBody(
          onRefresh: () async {
            await Future.wait([
              _initialLoad(),
              _loadLiveStreamSettings(),
            ]);
          },
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 52),
                child: Center(child: CircularProgressIndicator(color: DP.gold)),
              )
            else if (_failed)
              EmptyCard('Could not load your scripture.', onRetry: _initialLoad)
            else if (_cur == null)
              const EmptyCard(
                  'The church has not broadcast a scripture yet. Please check back soon.')
            else
              _verse(context, p, _cur!),
            const InspirationSlider(),
            if (_cur != null) _reflectionCard(context),
            _liveStreamCard(),
            _channelsSection(),
          ],
        ),
      ),
    ]);
  }

  Widget _homeHeader(Profile profile) {
    final fullName = profile.fullName?.trim() ?? '';
    final name = fullName.isEmpty ? 'friend' : profile.firstName;
    final initials = fullName.isEmpty
        ? 'DP'
        : fullName
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part.characters.first.toUpperCase())
            .join();
    return ClipPath(
      clipper: _HeaderWaveClipper(),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0874E8), Color(0xFF0756C5)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(17, 7, 17, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: DPBrand(light: true, iconSize: 36, fontSize: 12),
                    ),
                  ),
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: Colors.white,
                    backgroundImage: profile.profilePhoto == null
                        ? null
                        : NetworkImage(profile.profilePhoto!),
                    child: profile.profilePhoto == null
                        ? Text(initials,
                            style: const TextStyle(
                                color: DP.blue,
                                fontWeight: FontWeight.w800,
                                fontSize: 11))
                        : null,
                  ),
                ]),
                const SizedBox(height: 9),
                Text(
                  'Hello, $name',
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: DP.serif,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.3,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'A word made for you',
                  style: TextStyle(color: Colors.white, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _liveStreamCard() {
    final c = context.dp;
    final settings = _liveStreamSettings;
    final canWatch = settings.canWatch;
    return DPCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (canWatch)
          ClipRRect(
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(DP.radius)),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.network(
                'https://img.youtube.com/vi/${settings.videoId}/hqdefault.jpg',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    _streamArtwork(available: true),
              ),
            ),
          )
        else
          _streamArtwork(available: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.play_circle_outline_rounded,
                    color: DP.gold, size: 21),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Church livestream',
                      style: TextStyle(
                          color: c.text,
                          fontFamily: DP.serif,
                          fontSize: 16,
                          fontWeight: FontWeight.w700)),
                ),
                if (canWatch)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: DP.danger.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(20),
                      border:
                          Border.all(color: DP.danger.withValues(alpha: .55)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.circle, size: 7, color: Color(0xFFFF6464)),
                        SizedBox(width: 6),
                        Text('LIVE',
                            style: TextStyle(
                                color: Color(0xFFFF7777),
                                fontSize: 11,
                                letterSpacing: .5,
                                fontWeight: FontWeight.w800)),
                      ],
                    ),
                  )
                else
                  Tag(_loadingLiveStream
                      ? 'CHECKING'
                      : _liveStreamError != null
                          ? 'UNAVAILABLE'
                          : 'OFF AIR'),
              ]),
              const SizedBox(height: 7),
              Text(
                _liveStreamError != null
                    ? 'Could not load the livestream settings: $_liveStreamError'
                    : settings.isLive && settings.videoId == null
                        ? 'The saved YouTube link is invalid. Please ask an admin to update it.'
                        : canWatch
                            ? 'The church livestream is available now.'
                            : 'The livestream will appear here when an admin turns it on.',
                style: TextStyle(color: c.muted, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 14),
              DPButton(
                canWatch ? 'Watch on YouTube' : 'Stream coming soon',
                icon: Icons.open_in_new_rounded,
                onPressed: canWatch ? () => unawaited(_openLiveStream()) : null,
              ),
            ],
          ),
        ),
      ]),
    );
  }

  /// The church's four channels, shown as a 2x2 grid of thumbnails.
  Widget _channelsSection() {
    final c = context.dp;
    final channels = [
      _Channel(
        name: 'YouTube',
        action: 'Watch',
        url: _youtubeChannelUrl,
        colors: const [Color(0xFFFF3B30), Color(0xFFCC0000)],
        icon:
            const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
      ),
      _Channel(
        name: 'WhatsApp',
        action: 'Join',
        url: _whatsappChannelUrl,
        colors: const [Color(0xFF34D366), Color(0xFF128C7E)],
        icon: Image.asset('assets/images/whatsapp_channel_icon.png',
            width: 30, height: 30),
      ),
      _Channel(
        name: 'Instagram',
        action: 'Follow',
        url: _instagramUrl,
        colors: const [
          Color(0xFFFEDA75),
          Color(0xFFFA7E1E),
          Color(0xFFD62976),
          Color(0xFF962FBF),
          Color(0xFF4F5BD5),
        ],
        icon: const Icon(Icons.camera_alt_outlined,
            color: Colors.white, size: 30),
      ),
      _Channel(
        name: 'Facebook',
        action: 'Like',
        url: _facebookUrl,
        colors: const [Color(0xFF3B82F6), Color(0xFF1666D8)],
        icon: const Icon(Icons.facebook, color: Colors.white, size: 32),
      ),
    ];

    return DPCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Our channels',
              style: TextStyle(
                  color: c.text,
                  fontFamily: DP.serif,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Follow the church for updates, services and encouragement.',
              style: TextStyle(color: c.muted, fontSize: 13, height: 1.4)),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.15,
            children: [for (final ch in channels) _channelTile(ch)],
          ),
        ],
      ),
    );
  }

  Widget _channelTile(_Channel ch) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: ch.colors,
          ),
        ),
        child: InkWell(
          onTap: () => _openChannel(ch.url, 'the ${ch.name} channel'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .2),
                    shape: BoxShape.circle,
                  ),
                  child: ch.icon,
                ),
                const Spacer(),
                Text(ch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Row(children: [
                  Text(ch.action,
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: .9),
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(width: 3),
                  Icon(Icons.arrow_forward_rounded,
                      size: 14, color: Colors.white.withValues(alpha: .9)),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _streamArtwork({required bool available}) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [DP.navy2, DP.card, Color(0xFF1E3760)],
          ),
        ),
        child: Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .08),
              shape: BoxShape.circle,
              border: Border.all(color: DP.gold.withValues(alpha: .45)),
            ),
            child: Icon(
              available
                  ? Icons.play_arrow_rounded
                  : Icons.wifi_tethering_rounded,
              color: DP.gold,
              size: 30,
            ),
          ),
        ),
      ),
    );
  }

  Widget _verse(BuildContext context, Profile p, Delivery d) {
    final c = context.dp;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          children: [
            PrintedScriptureCard(reference: d.reference, body: d.body),
            DPCard(
              padding: const EdgeInsets.fromLTRB(15, 5, 11, 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (d.note != null && d.note!.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 5, bottom: 8),
                      child: Text(
                        d.note!,
                        style: TextStyle(
                            color: c.muted, fontSize: 12.5, height: 1.4),
                      ),
                    ),
                  ],
                  Row(children: [
                    const Icon(Icons.calendar_today_outlined,
                        size: 15, color: DP.navy2),
                    const SizedBox(width: 6),
                    Text(fmtDate(d.deliveredAt),
                        style: const TextStyle(
                            color: DP.navy,
                            fontSize: 11,
                            fontWeight: FontWeight.w600)),
                    const Spacer(),
                    IconButton(
                      tooltip: d.saved ? 'Remove from saved' : 'Save scripture',
                      visualDensity: VisualDensity.compact,
                      onPressed: _saving ? null : () => _toggleSave(p),
                      icon: _saving
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: DP.blue))
                          : Icon(
                              d.saved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: d.saved ? DP.blue : DP.navy2,
                            ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reflectionCard(BuildContext context) {
    final p = SessionScope.of(context).profile!;
    final c = context.dp;
    return DPCard(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () =>
              setState(() => _reflectionExpanded = !_reflectionExpanded),
          child: Row(children: [
            const Icon(Icons.chat_bubble_outline_rounded,
                color: DP.navy2, size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('How did it speak to you?',
                  style: TextStyle(
                      color: DP.navy,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ),
            Icon(
              _reflectionExpanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.chevron_right_rounded,
              color: DP.navy2,
            ),
          ]),
        ),
        if (_reflectionExpanded) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _fb,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.newline,
            decoration: const InputDecoration(
              hintText: 'Write your reflection…',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 10),
          DPButton('Send reflection',
              busy: _sending,
              busyLabel: 'Sending…',
              onPressed: () => _sendFeedback(p)),
          for (final f in _feedback)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                  color: c.surface2, borderRadius: BorderRadius.circular(12)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f.message,
                        style: const TextStyle(color: DP.navy, height: 1.4)),
                    const SizedBox(height: 5),
                    Text(fmtDate(f.createdAt),
                        style: TextStyle(fontSize: 11, color: c.muted)),
                  ]),
            ),
        ],
      ]),
    );
  }
}

class _HeaderWaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height - 18)
    ..cubicTo(size.width * .28, size.height - 3, size.width * .7,
        size.height - 42, size.width, size.height - 26)
    ..lineTo(size.width, 0)
    ..close();

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _Channel {
  final String name;
  final String action;
  final String url;
  final List<Color> colors;
  final Widget icon;

  const _Channel({
    required this.name,
    required this.action,
    required this.url,
    required this.colors,
    required this.icon,
  });
}
