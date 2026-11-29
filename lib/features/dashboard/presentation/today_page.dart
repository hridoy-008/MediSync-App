import 'dart:math' as math;

import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/data/local_store.dart';
import '../../../core/design_system/design_system.dart';
import '../../../core/localization/l10n.dart';
import '../../../core/localization/locale_controller.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/utils/bangla_numerals.dart';
import '../../../core/utils/calendar_helper.dart';
import '../../../core/utils/google_calendar_service.dart';
import '../../../core/utils/motivational_messages.dart';
import '../../../core/utils/recurrence.dart';
import '../../../core/utils/time_format.dart';
import '../../../domain/entities/reminder.dart';
import '../../../domain/enums.dart';
import '../../reminders/domain/timeline_item.dart';
import '../../reminders/presentation/meal_edit_sheet.dart';
import 'dashboard_controller.dart';

class TodayPage extends StatefulWidget {
  const TodayPage({super.key});

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  final ScrollController _scrollController = ScrollController();
  late final DashboardController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.find<DashboardController>();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final colors = context.colors;
    final bangla = Get.find<LocaleController>().isBangla;

    return SafeArea(
      child: Obx(() {
        if (controller.loading.value) {
          return const LoadingState();
        }
        final items = controller.timeline;
        return RefreshIndicator(
          onRefresh: controller.onResume,
          child: CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverToBoxAdapter(child: _Header(bangla: bangla)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    0,
                  ),
                  child: _WeatherTimeCard(bangla: bangla),
                ),
              ),
              SliverToBoxAdapter(child: _StatusSummarySection(bangla: bangla)),
              if (items.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: EmptyState(
                      icon: Icons.event_available_outlined,
                      title: l.noRemindersToday,
                      message: l.noRemindersTodayBody,
                      actionLabel: l.addPrescription,
                      onAction: () => Get.toNamed(AppRoutes.capture),
                    ),
                  ),
                )
              else
                SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, i) {
                    final item = items[i];
                    final now = controller.currentTime.value;
                    final isToday = controller.isTodaySelected;
                    final graceEnd = item.scheduledTime.add(
                        Duration(minutes: item.reminder.graceWindowMins));
                    final isWindowPassed = now.isAfter(graceEnd);
                    final isMeal = item.reminder.isMeal ||
                        item.type == ReminderType.meal ||
                        item.mealConfig != null;

                    // Check if the user has explicitly confirmed an action for this meal
                    final hasUserConfirmedAction = controller.logs.any((l) {
                      final lt = (l.confirmedAt ?? l.scheduledTime).toLocal();
                      final st = item.scheduledTime.toLocal();
                      return l.reminderId == item.reminder.id &&
                          lt.year == st.year &&
                          lt.month == st.month &&
                          lt.day == st.day &&
                          l.confirmedAt != null;
                    });

                    // For meal cards, the UI status must NEVER automatically display Missed
                    // merely because the scheduled meal time has passed.
                    // Only an explicit user action (e.g. pressing Taken or Missed) updates the visual status.
                    // If the user has not recorded anything, display status is strictly Pending.
                    ReminderStatus effectiveStatus = item.status;
                    if (isMeal) {
                      if (item.status == ReminderStatus.taken) {
                        effectiveStatus = ReminderStatus.taken;
                      } else if (item.status == ReminderStatus.missed &&
                          hasUserConfirmedAction) {
                        effectiveStatus = ReminderStatus.missed;
                      } else if (item.status == ReminderStatus.snoozed ||
                          item.status == ReminderStatus.skipped) {
                        effectiveStatus = item.status;
                      } else {
                        effectiveStatus = ReminderStatus.pending;
                      }
                    }

                    final hasLog = controller.logs.any((l) {
                      final lt =
                          (l.confirmedAt ?? l.scheduledTime).toLocal();
                      final st = item.scheduledTime.toLocal();
                      return l.reminderId == item.reminder.id &&
                          lt.year == st.year &&
                          lt.month == st.month &&
                          lt.day == st.day;
                    });

                    final isConfirmed = effectiveStatus == ReminderStatus.taken ||
                        effectiveStatus == ReminderStatus.snoozed ||
                        effectiveStatus == ReminderStatus.skipped ||
                        effectiveStatus == ReminderStatus.missed ||
                        hasLog;
                    final isDue = !now.isBefore(item.scheduledTime);
                    final canAct = isToday && !isConfirmed;

                    String? statusLabel;
                    Color? statusColor;

                    if (effectiveStatus == ReminderStatus.pending) {
                      if (isDue) {
                        statusLabel = isMeal
                            ? (bangla ? 'রেকর্ড করা হয়নি' : 'Pending')
                            : (bangla ? 'সময় হয়েছে' : 'Due');
                        statusColor = colors.warning;
                      } else {
                        statusLabel = isMeal
                            ? (bangla ? 'নির্ধারিত' : 'Scheduled')
                            : (bangla ? 'আসন্ন' : 'Upcoming');
                        statusColor = colors.info;
                      }
                    } else if (effectiveStatus == ReminderStatus.taken) {
                      statusLabel = l.taken;
                      statusColor = colors.success;
                    } else if (effectiveStatus == ReminderStatus.missed) {
                      statusLabel = l.missed;
                      statusColor = colors.danger;
                    } else if (effectiveStatus == ReminderStatus.snoozed) {
                      statusLabel = l.snooze;
                      statusColor = colors.warning;
                    } else if (effectiveStatus == ReminderStatus.skipped) {
                      statusLabel = l.skip;
                      statusColor = colors.onSurfaceMuted;
                    }

                    final emphasized =
                        controller.nextUp.value?.scheduledTime ==
                                item.scheduledTime &&
                            controller.nextUp.value?.reminder.id ==
                                item.reminder.id;
                    final isMedicine = item.type == ReminderType.medicine;
                    final targetCount = isMedicine
                        ? controller.getMedicineTargetCount(item.reminder.id)
                        : null;
                    final completedCount = isMedicine
                        ? controller
                            .getMedicineCompletedCount(item.reminder.id)
                        : null;

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md),
                      child: ReminderCard(
                        type: item.type,
                        title: item.reminder.title,
                        subtitle: item.reminder.subtitle,
                        timeLabel: TimeFormat.fromDateTime(
                            item.scheduledTime,
                            bangla: bangla),
                        status: effectiveStatus,
                        statusLabel: statusLabel,
                        statusColor: statusColor,
                        emphasized: emphasized,
                        takenLabel: l.taken,
                        snoozeLabel: l.snooze,
                        skipLabel: l.skip,
                        missedLabel: l.missed,
                        isActionable: true,
                        isConfirmed: isConfirmed,
                        onTaken: () {
                          if (!isToday) {
                            controller.act(item, ReminderAction.taken);
                          } else {
                            _showMathVerificationDialog(
                              context: context,
                              activityTitle: item.reminder.title,
                              targetStatus: ReminderStatus.taken,
                              actionName: l.taken,
                              color: colors.success,
                              isBangla: bangla,
                              onVerified: () => controller.act(
                                  item, ReminderAction.taken),
                            );
                          }
                        },
                        onSnooze: () {
                          if (!isToday) {
                            controller.act(item, ReminderAction.snoozed);
                          } else {
                            _showMathVerificationDialog(
                              context: context,
                              activityTitle: item.reminder.title,
                              targetStatus: ReminderStatus.snoozed,
                              actionName: l.snooze,
                              color: colors.warning,
                              isBangla: bangla,
                              onVerified: () => controller.act(
                                  item, ReminderAction.snoozed),
                            );
                          }
                        },
                        onSkip: () {
                          if (!isToday) {
                            controller.act(item, ReminderAction.skipped);
                          } else {
                            _showMathVerificationDialog(
                              context: context,
                              activityTitle: item.reminder.title,
                              targetStatus: ReminderStatus.skipped,
                              actionName: l.skip,
                              color: colors.onSurfaceMuted,
                              isBangla: bangla,
                              onVerified: () => controller.act(
                                  item, ReminderAction.skipped),
                            );
                          }
                        },
                        onMissed: () {
                          if (!isToday) {
                            controller.act(item, ReminderAction.missed);
                          } else {
                            _showMathVerificationDialog(
                              context: context,
                              activityTitle: item.reminder.title,
                              targetStatus: ReminderStatus.missed,
                              actionName: l.missed,
                              color: colors.danger,
                              isBangla: bangla,
                              onVerified: () => controller.act(
                                  item, ReminderAction.missed),
                            );
                          }
                        },
                        stockCount: item.reminder.stockCount,
                        isLowStock: item.reminder.isLowStock,
                        completedCount: completedCount,
                        targetCount: targetCount,
                        onIncrement: isMedicine
                            ? () => controller
                                .incrementMedicineDose(item.reminder.id)
                            : null,
                        onDecrement: isMedicine
                            ? () => controller
                                .decrementMedicineDose(item.reminder.id)
                            : null,
                        mealDetails: MealDetailsSection(
                          linkedMedicineSummary: item.linkedMedicineSummary,
                          preMealSummary: item.preMealSummary,
                        ),
                        dietMealOptions: item.dietMealOptions,
                        imagePath: item.mealImagePath,
                        recommendedFood: item.recommendedFood,
                        description: item.mealDescription,
                        isBangla: bangla,
                        onEdit: isConfirmed
                            ? () => _showEditActionSheet(
                                  context: context,
                                  item: item,
                                  isBangla: bangla,
                                  controller: controller,
                                )
                            : (item.type == ReminderType.meal &&
                                    item.mealConfig != null)
                                ? () {
                                    showMealEditSheet(
                                      context: context,
                                      meal: item.mealConfig!,
                                      onSave: controller.updateMeal,
                                    );
                                  }
                                : null,
                      ),
                    );
                  },
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    0,
                  ),
                  child: _WaterTrackerCard(l: l),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    0,
                  ),
                  child: _ExercisePlanCard(l: l),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    0,
                  ),
                  child: _GoogleCalendarCard(l: l),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.xxl,
                  ),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AdherenceHeatmap(
                          logs: controller.logs,
                          isBangla: bangla,
                          selectedDate: controller.selectedDate.value,
                          onDateSelected: (day) {
                            controller.selectDate(day);
                            if (_scrollController.hasClients) {
                              _scrollController.animateTo(
                                0,
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOut,
                              );
                            }
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () =>
                                Get.toNamed(AppRoutes.activityHistory),
                            icon: const Icon(Icons.history, size: 18),
                            label: Text(l.activityHistory),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

class _Header extends GetView<DashboardController> {
  const _Header({required this.bangla});
  final bool bangla;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs),
      child: Obx(() {
        final name = controller.profile.value.name;
        final isToday = controller.isTodaySelected;
        final selDate = controller.selectedDate.value;
        final dateStr = TimeFormat.formatDate(selDate, isBangla: bangla);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty
                            ? l.todayGreeting
                            : '${l.todayGreeting}, $name',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Text(
                        isToday ? l.todayTitle : dateStr,
                        style: Theme.of(context).textTheme.displayLarge,
                      ),
                    ],
                  ),
                ),
                AdherenceRing(
                  done: controller.doneCount.value,
                  total: controller.totalCount.value,
                ),
              ],
            ),
            if (!isToday) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.today, size: 16),
                    label: Text(l.backToToday),
                    onPressed: controller.resetToToday,
                  ),
                ],
              ),
            ],
          ],
        );
      }),
    );
  }
}

class _WaterTrackerCard extends GetView<DashboardController> {
  const _WaterTrackerCard({required this.l});
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final consumed = controller.waterConsumedGlasses.value;
      final target = controller.waterTargetGlasses.value;
      final remaining = (target - consumed).clamp(0, 999);
      final isComplete = consumed >= target;
      final progress = target == 0 ? 0.0 : (consumed / target).clamp(0.0, 1.0);

      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    children: [
                      Icon(Icons.water_drop,
                          color: context.colors.primary, size: 22),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(l.waterTracker,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  '$consumed / $target ${l.glasses}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: context.colors.primary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: context.colors.surfaceVariant,
                valueColor: AlwaysStoppedAnimation(
                  isComplete ? context.colors.success : context.colors.primary,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (isComplete)
                  Flexible(
                    child: Row(
                      children: [
                        Icon(Icons.check_circle,
                            color: context.colors.success, size: 16),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            l.goalReached,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: context.colors.success,
                                      fontWeight: FontWeight.bold,
                                    ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: Text(
                      l.remainingGlasses(remaining),
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      tooltip: l.removeGlass,
                      onPressed:
                          consumed > 0 ? controller.decrementWater : null,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: controller.incrementWater,
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(l.addGlass),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
    });
  }
}

class _ExercisePlanCard extends GetView<DashboardController> {
  const _ExercisePlanCard({required this.l});
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    final bangla = Get.find<LocaleController>().isBangla;
    return Obx(() {
      final plan = controller.exercisePlan.value;
      if (plan == null) return const SizedBox.shrink();
      final totalMins =
          plan.items.fold<int>(0, (sum, e) => sum + e.durationMins);
      final completedItems = controller.completedExercises;

      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.fitness_center,
                        color: context.colors.primary, size: 22),
                    const SizedBox(width: AppSpacing.xs),
                    Text(l.exercisePlan,
                        style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
                TextButton(
                  onPressed: () => controller.setTab(2),
                  child: Text(bangla ? 'বিস্তারিত' : 'View Plan'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${l.exerciseDuration}: $totalMins min',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.colors.onSurfaceMuted,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.xs),
            ...plan.items.map((item) {
              final isDone = completedItems.contains(item.name);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Checkbox(
                      value: isDone,
                      onChanged: (val) =>
                          controller.toggleExerciseCompleted(item.name),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  decoration: isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: isDone
                                      ? context.colors.onSurfaceMuted
                                      : null,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                          Text(
                            '${item.durationMins} min',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: context.colors.onSurfaceMuted,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      );
    });
  }
}

class _WeatherTimeCard extends GetView<DashboardController> {
  const _WeatherTimeCard({required this.bangla});
  final bool bangla;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final now = DateTime.now();
    final timeStr = TimeFormat.fromDateTime(now, bangla: bangla);
    final location = bangla ? 'ঢাকা, বাংলাদেশ' : 'Dhaka, Bangladesh';

    return Obx(() {
      final temp = controller.currentTemperature.value;
      final condition = controller.weatherCondition.value;
      final humidity = controller.weatherHumidity.value;
      final wind = controller.weatherWind.value;
      final feelsLike = temp + 2;

      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              colors.primary.withOpacity(0.16),
              colors.primaryContainer.withOpacity(0.35),
              colors.surfaceVariant.withOpacity(0.5),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: colors.primary.withOpacity(0.3), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: colors.primary.withOpacity(0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Location & Live Time
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.primary.withOpacity(0.25),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.wb_sunny_rounded, color: Colors.amber, size: 26),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          location,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: colors.success,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${bangla ? 'লাইভ আপডেট' : 'Live'}: $timeStr',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.primary.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                  child: Text(
                    bangla ? 'প্রিমিয়াম আবহাওয়া' : 'Premium Weather',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            
            // Middle Row: Temperature & Condition & Feels Like
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$temp',
                          style: Theme.of(context).textTheme.displaySmall?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.bold,
                                height: 1.0,
                              ),
                        ),
                        Text(
                          '°C',
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      condition,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${bangla ? 'অনুভূত হয়' : 'Feels like'} $feelsLike°C',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.surface.withOpacity(0.6),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: colors.outline.withOpacity(0.2)),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.health_and_safety_outlined, color: colors.success, size: 28),
                      const SizedBox(height: 4),
                      Text(
                        bangla ? 'বায়ু: ভালো' : 'AQI: Good',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colors.success,
                            ),
                      ),
                      Text(
                        '42 µg/m³',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 10,
                              color: colors.onSurfaceMuted,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            
            const SizedBox(height: AppSpacing.md),
            Divider(color: colors.outline.withOpacity(0.3), height: 1),
            const SizedBox(height: AppSpacing.md),
            
            // Bottom Details Grid: Humidity, Wind, UV, Pressure
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _detailChip(context, Icons.water_drop_outlined, '${bangla ? 'আর্দ্রতা' : 'Humidity'}\n$humidity', colors),
                _detailChip(context, Icons.air_rounded, '${bangla ? 'বাতাস' : 'Wind'}\n$wind', colors),
                _detailChip(context, Icons.wb_sunny_outlined, '${bangla ? 'ইউভি' : 'UV Index'}\n3.2 Low', colors),
                _detailChip(context, Icons.speed_rounded, '${bangla ? 'চাপ' : 'Pressure'}\n1012 hPa', colors),
              ],
            ),
            
            const SizedBox(height: AppSpacing.md),
            // Wellness Advice Banner
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
                children: [
                  Icon(Icons.lightbulb_outline_rounded, color: colors.primary, size: 18),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      bangla
                          ? '✨ স্বাস্থ্য টিপস: মনোরম আবহাওয়া! আজ হালকা হাঁটা এবং পর্যাপ্ত পানি পানের জন্য আদর্শ সময়।'
                          : '✨ Wellness Tip: Pleasant weather! Great conditions for a light walk & hydration.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: colors.onSurface,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _detailChip(BuildContext context, IconData icon, String text, ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surface.withOpacity(0.5),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.outline.withOpacity(0.15)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colors.primary),
          const SizedBox(width: 5),
          Text(
            text,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                  height: 1.2,
                ),
            textAlign: TextAlign.left,
          ),
        ],
      ),
    );
  }
}

class _StatusSummarySection extends StatelessWidget {
  const _StatusSummarySection({required this.bangla});
  final bool bangla;

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<DashboardController>();
    final l = context.l10n;
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: Obx(() {
        final taken = controller.takenCount.value;
        final missed = controller.missedCount.value;
        final snoozed = controller.snoozedCount.value;

        return Row(
          children: [
            Expanded(
              child: _SummaryCard(
                icon: Icons.check_circle_outline,
                label: l.taken,
                count: taken,
                color: colors.success,
                bangla: bangla,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _SummaryCard(
                icon: Icons.cancel_outlined,
                label: l.missed,
                count: missed,
                color: colors.danger,
                bangla: bangla,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _SummaryCard(
                icon: Icons.snooze,
                label: l.snooze,
                count: snoozed,
                color: colors.warning,
                bangla: bangla,
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.bangla,
  });

  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final bool bangla;

  @override
  Widget build(BuildContext context) {
    final countStr = BanglaNumerals.localize(count, isBangla: bangla);

    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.sm,
        horizontal: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: color.withOpacity(0.25),
          width: 1,
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 4),
              Text(
                countStr,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showMathVerificationDialog({
  required BuildContext context,
  required String activityTitle,
  required ReminderStatus targetStatus,
  required String actionName,
  required Color color,
  required VoidCallback onVerified,
  required bool isBangla,
}) async {
  final random = math.Random();
  final a = random.nextInt(15) + 1;
  final b = random.nextInt(15) + 1;
  final correctAnswer = a + b;

  final numA = BanglaNumerals.localize(a, isBangla: isBangla);
  final numB = BanglaNumerals.localize(b, isBangla: isBangla);

  final textController = TextEditingController();
  String? errorText;

  void confirmAction(BuildContext dialogContext) {
    final val = int.tryParse(
        BanglaNumerals.toWestern(textController.text.trim()));
    if (val == correctAnswer) {
      Navigator.of(dialogContext).pop();
      onVerified();
      final msg = getMotivationalMessage(
        activityTitle: activityTitle,
        status: targetStatus,
        isBangla: isBangla,
      );
      if (msg.isNotEmpty) {
        Get.snackbar(
          actionName,
          msg,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: color,
          colorText: Colors.white,
          duration: const Duration(seconds: 4),
          margin: const EdgeInsets.all(AppSpacing.md),
        );
      }
    } else {
      errorText = isBangla
          ? 'ভুল উত্তর, আবার চেষ্টা করুন!'
          : 'Incorrect answer, try again!';
    }
  }

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            title: Row(
              children: [
                Icon(Icons.calculate_outlined, color: color),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    isBangla ? 'যাচাইকরণ গাণিতিক প্রশ্ন' : 'Math Verification',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isBangla
                      ? '$actionName করার পূর্বে নিচের হিসাবটি নিশ্চিত করুন:'
                      : 'Please solve this calculation to confirm $actionName:',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$numA + $numB = ?',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: textController,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: isBangla ? 'উত্তর লিখুন' : 'Enter Answer',
                    errorText: errorText,
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) {
                    setState(() {
                      confirmAction(dialogContext);
                    });
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(isBangla ? 'বাতিল' : 'Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: color),
                onPressed: () {
                  setState(() {
                    confirmAction(dialogContext);
                  });
                },
                child: Text(
                  isBangla ? 'নিশ্চিত করুন' : 'Confirm',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

void _showEditActionSheet({
  required BuildContext context,
  required TimelineItem item,
  required bool isBangla,
  required DashboardController controller,
}) {
  showModalBottomSheet<void>(
    context: context,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
    ),
    builder: (sheetContext) {
      final colors = context.colors;
      return Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isBangla ? 'রিমাইন্ডার স্ট্যাটাস এডিট করুন' : 'Edit Reminder Action',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: AppSpacing.md),
            ListTile(
              leading: Icon(Icons.check_circle_outline, color: colors.success),
              title: Text(isBangla ? 'গৃহীত (Taken)' : 'Taken'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showMathVerificationDialog(
                  context: context,
                  activityTitle: item.reminder.title,
                  targetStatus: ReminderStatus.taken,
                  actionName: isBangla ? 'গৃহীত' : 'Taken',
                  color: colors.success,
                  isBangla: isBangla,
                  onVerified: () => controller.act(item, ReminderAction.taken),
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.snooze, color: colors.warning),
              title: Text(isBangla ? 'স্নুজ (Snooze)' : 'Snooze'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showMathVerificationDialog(
                  context: context,
                  activityTitle: item.reminder.title,
                  targetStatus: ReminderStatus.snoozed,
                  actionName: isBangla ? 'স্নুজ' : 'Snooze',
                  color: colors.warning,
                  isBangla: isBangla,
                  onVerified: () => controller.act(item, ReminderAction.snoozed),
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.close, color: colors.onSurfaceMuted),
              title: Text(isBangla ? 'বাদ (Skip)' : 'Skip'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showMathVerificationDialog(
                  context: context,
                  activityTitle: item.reminder.title,
                  targetStatus: ReminderStatus.skipped,
                  actionName: isBangla ? 'বাদ' : 'Skip',
                  color: colors.onSurfaceMuted,
                  isBangla: isBangla,
                  onVerified: () => controller.act(item, ReminderAction.skipped),
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.error_outline, color: colors.danger),
              title: Text(isBangla ? 'মিসড (Missed)' : 'Missed'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showMathVerificationDialog(
                  context: context,
                  activityTitle: item.reminder.title,
                  targetStatus: ReminderStatus.missed,
                  actionName: isBangla ? 'মিসড' : 'Missed',
                  color: colors.danger,
                  isBangla: isBangla,
                  onVerified: () => controller.act(item, ReminderAction.missed),
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: Icon(Icons.calendar_month, color: colors.primary),
              title: Text(isBangla ? 'গুগল ক্যালেন্ডারে যোগ করুন' : 'Add to Google Calendar'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                CalendarHelper.addReminderToCalendar(item.reminder, item.scheduledTime);
              },
            ),
            ListTile(
              leading: Icon(Icons.refresh, color: colors.primary),
              title: Text(isBangla ? 'রিসেট করুন (Pending-এ ফেরান)' : 'Reset to Pending'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                controller.resetAction(item);
              },
            ),
          ],
        ),
      );
    },
  );
}

class _GoogleCalendarCard extends GetView<DashboardController> {
  const _GoogleCalendarCard({required this.l});
  final AppLocalizations l;

  IconData _iconForEvent(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('dr') || lower.contains('doctor') || lower.contains('ডাক্তার')) {
      return Icons.medical_services_rounded;
    } else if (lower.contains('hospital') || lower.contains('clinic') || lower.contains('হাসপাতাল')) {
      return Icons.local_hospital_rounded;
    } else if (lower.contains('test') || lower.contains('lab') || lower.contains('blood') || lower.contains('টেস্ট')) {
      return Icons.biotech_rounded;
    } else if (lower.contains('dental') || lower.contains('teeth') || lower.contains('দাঁত')) {
      return Icons.healing_rounded;
    } else if (lower.contains('eye') || lower.contains('vision') || lower.contains('চোখ')) {
      return Icons.remove_red_eye_rounded;
    } else if (lower.contains('exercise') || lower.contains('gym') || lower.contains('ব্যায়াম')) {
      return Icons.fitness_center_rounded;
    }
    return Icons.event_available_rounded;
  }

  void _showAddAppointmentDialog(
      BuildContext context, DashboardController controller, bool bangla) {
    final titleController = TextEditingController();
    final descController = TextEditingController();
    var selectedDate = controller.selectedDate.value;
    TimeOfDay selectedTime = const TimeOfDay(hour: 10, minute: 0);
    String selectedCategory = 'Doctor';
    final categories = ['Doctor', 'Hospital', 'Lab Test', 'Dental', 'General'];
    final categoryIcons = {
      'Doctor': Icons.medical_services_rounded,
      'Hospital': Icons.local_hospital_rounded,
      'Lab Test': Icons.biotech_rounded,
      'Dental': Icons.healing_rounded,
      'General': Icons.event_available_rounded,
    };

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        return StatefulBuilder(
          builder: (stContext, setStateModal) {
            return Container(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                MediaQuery.of(sheetContext).viewInsets.bottom + AppSpacing.lg,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppRadius.lg)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.medical_services_rounded, color: Colors.blue, size: 22),
                          const SizedBox(width: 8),
                          Text(
                            bangla ? 'ডাক্তার অ্যাপয়েন্টমেন্ট বা চেকআপ যোগ করুন' : 'Add Doctor Appointment / Checkup',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    bangla ? 'ক্যাটেগরি নির্বাচন করুন' : 'Select Category',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: categories.map((cat) {
                        final isSel = selectedCategory == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: Icon(categoryIcons[cat], size: 16, color: isSel ? Colors.white : Colors.blue),
                            label: Text(cat),
                            selected: isSel,
                            selectedColor: Colors.blue,
                            labelStyle: TextStyle(color: isSel ? Colors.white : colors.onSurface),
                            onSelected: (_) => setStateModal(() => selectedCategory = cat),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: titleController,
                    decoration: InputDecoration(
                      labelText: bangla ? 'শিরোনাম (যেমন: Dr. Rahman - Checkup)' : 'Title (e.g. Dr. Rahman - Checkup)',
                      prefixIcon: const Icon(Icons.badge_outlined),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: sheetContext,
                              initialDate: selectedDate,
                              firstDate: DateTime.now().subtract(const Duration(days: 365)),
                              lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                            );
                            if (picked != null) {
                              setStateModal(() => selectedDate = picked);
                            }
                          },
                          icon: const Icon(Icons.calendar_today_rounded, size: 18),
                          label: Text(TimeFormat.formatDate(selectedDate, isBangla: bangla)),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: sheetContext,
                              initialTime: selectedTime,
                            );
                            if (picked != null) {
                              setStateModal(() => selectedTime = picked);
                            }
                          },
                          icon: const Icon(Icons.access_time_rounded, size: 18),
                          label: Text(selectedTime.format(sheetContext)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: descController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: bangla ? 'বিবরণ বা হাসপাতাল (ঐচ্ছিক)' : 'Description / Hospital (Optional)',
                      prefixIcon: const Icon(Icons.description_outlined),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                      onPressed: () async {
                        final title = titleController.text.trim();
                        if (title.isEmpty) {
                          Get.snackbar('Error', bangla ? 'দয়া করে একটি শিরোনাম দিন' : 'Please enter a title',
                              backgroundColor: Colors.red, colorText: Colors.white);
                          return;
                        }
                        final prefix = switch (selectedCategory) {
                          'Doctor' => '🩺 ',
                          'Hospital' => '🏥 ',
                          'Lab Test' => '🔬 ',
                          'Dental' => '🦷 ',
                          _ => '📅 ',
                        };
                        final finalTitle = title.startsWith('🩺') || title.startsWith('🏥') || title.startsWith('🔬') || title.startsWith('🦷') || title.startsWith('📅')
                            ? title
                            : '$prefix$title';

                        final start = DateTime(
                          selectedDate.year,
                          selectedDate.month,
                          selectedDate.day,
                          selectedTime.hour,
                          selectedTime.minute,
                        );
                        final end = start.add(const Duration(minutes: 30));
                        final newEvent = GoogleCalendarEvent(
                          id: 'custom_appt_${DateTime.now().millisecondsSinceEpoch}',
                          title: finalTitle,
                          startTime: start,
                          endTime: end,
                          description: descController.text.trim().isEmpty ? null : descController.text.trim(),
                        );

                        controller.googleCalendarEvents.add(newEvent);
                        final dateStr = '${selectedDate.year}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}';
                        final cacheKey = 'gcalendar_cache_$dateStr';
                        if (LocalStore.instance.isReady) {
                          final existing = LocalStore.instance.singletons.get(cacheKey);
                          final List list = (existing is Map && existing['events'] is List)
                              ? List.from(existing['events'] as List)
                              : [];
                          list.add(newEvent.toMap());
                          await LocalStore.instance.singletons.put(cacheKey, {'events': list});
                        }

                        final nativeCalEvent = Event(
                          title: finalTitle,
                          description: descController.text.trim().isEmpty ? 'Doctor Appointment / Hospital Checkup' : descController.text.trim(),
                          location: selectedCategory,
                          startDate: start,
                          endDate: end,
                          allDay: false,
                        );
                        Add2Calendar.addEvent2Cal(nativeCalEvent);

                        Navigator.of(sheetContext).pop();
                        Get.snackbar(
                          bangla ? 'অ্যাপয়েন্টমেন্ট যোগ হয়েছে' : 'Appointment Added',
                          bangla ? 'সফলভাবে ক্যালেন্ডারে যোগ করা হয়েছে!' : 'Successfully added to your calendar!',
                          backgroundColor: Colors.green,
                          colorText: Colors.white,
                          snackPosition: SnackPosition.BOTTOM,
                        );
                      },
                      icon: const Icon(Icons.save_rounded),
                      label: Text(
                        bangla ? 'অ্যাপয়েন্টমেন্ট সংরক্ষণ করুন' : 'Save Appointment',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          },
        );
      },
    );
  }

  void _showEventDetailsBottomSheet(
      BuildContext context, GoogleCalendarEvent event, bool bangla) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = context.colors;
        return Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.lg)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.outline.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: const Icon(Icons.event_rounded,
                        color: Colors.blue, size: 24),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      event.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  const Icon(Icons.access_time_rounded,
                      size: 18, color: Colors.grey),
                  const SizedBox(width: 8),
                  Text(
                    '${TimeFormat.fromDateTime(event.startTime, bangla: bangla)} - ${TimeFormat.fromDateTime(event.endTime, bangla: bangla)}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
              if (event.description != null &&
                  event.description!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.description_outlined,
                        size: 18, color: Colors.grey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        event.description!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    CalendarHelper.addReminderToCalendar(
                      Reminder(
                        id: event.id,
                        type: ReminderType.medicine,
                        title: event.title,
                        subtitle: event.description ?? '',
                        recurrence: const RecurrenceRule(
                            frequency: RecurrenceFrequency.once),
                      ),
                      event.startTime,
                    );
                  },
                  icon: const Icon(Icons.calendar_month_rounded,
                      color: Colors.white),
                  label: Text(
                    bangla
                        ? 'গুগল ক্যালেন্ডারে সিঙ্ক করুন'
                        : 'Sync to Google Calendar',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bangla = Get.find<LocaleController>().isBangla;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.85, end: 1.0),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) {
        return Transform.scale(
          scale: scale,
          child: Opacity(
            opacity: ((scale - 0.85) / 0.15).clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
      child: Obx(() {
        final isConnected = controller.isGoogleCalendarConnected.value;
        final events = controller.googleCalendarEvents;

        bool hasConflict(GoogleCalendarEvent e) {
          for (final item in controller.timeline) {
            final t = item.scheduledTime;
            if (t.isAfter(e.startTime.subtract(const Duration(minutes: 30))) &&
                t.isBefore(e.endTime.add(const Duration(minutes: 30)))) {
              return true;
            }
          }
          return false;
        }

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.blue.withOpacity(0.09),
                Colors.indigo.withOpacity(0.03),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: Colors.blue.withOpacity(0.3), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.blue.withOpacity(0.08),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: const Icon(Icons.calendar_month_rounded,
                            color: Colors.blue, size: 20),
                      ),
                      const SizedBox(width: AppSpacing.xs + 2),
                      Expanded(
                        child: Text(
                          bangla
                              ? 'গুগল ক্যালেন্ডার ইভেন্ট'
                              : 'Google Calendar Events',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isConnected)
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline_rounded,
                            color: Colors.blue, size: 22),
                        tooltip: bangla ? 'ডাক্তার অ্যাপয়েন্টমেন্ট বা চেকআপ যোগ করুন' : 'Add Doctor Appointment',
                        onPressed: () => _showAddAppointmentDialog(context, controller, bangla),
                      ),
                    if (!isConnected)
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                        ),
                        onPressed: controller.connectGoogleCalendar,
                        child: Text(bangla ? 'সংযুক্ত করুন' : 'Connect',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                      )
                    else
                      TextButton(
                        onPressed: controller.disconnectGoogleCalendar,
                        child: Text(
                          bangla ? 'বিচ্ছিন্ন করুন' : 'Disconnect',
                          style: const TextStyle(
                              color: Colors.red,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: isConnected
                  ? Column(
                      key: const ValueKey('connected'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: AppSpacing.xs),
                        const Divider(height: 1),
                        const SizedBox(height: AppSpacing.xs),
                        if (events.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.xs),
                            child: Text(
                              bangla
                                  ? 'আজকের জন্য কোনো গুগল ক্যালেন্ডার ইভেন্ট নেই।'
                                  : 'No Google Calendar events for today.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: context.colors.onSurfaceMuted,
                                    fontStyle: FontStyle.italic,
                                  ),
                            ),
                          ),
                        if (events.isNotEmpty)
                          ...events.map(
                            (e) {
                              final conflict = hasConflict(e);
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeInOut,
                                margin: const EdgeInsets.only(bottom: 6),
                                decoration: BoxDecoration(
                                  color: conflict
                                      ? Colors.orange.withOpacity(0.08)
                                      : context.colors.surfaceVariant
                                          .withOpacity(0.25),
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.sm),
                                  border: Border.all(
                                    color: conflict
                                        ? Colors.orange.withOpacity(0.4)
                                        : Colors.blue.withOpacity(0.2),
                                    width: conflict ? 1.5 : 1,
                                  ),
                                ),
                                child: InkWell(
                                  onTap: () => _showEventDetailsBottomSheet(
                                      context, e, bangla),
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.sm),
                                  child: Padding(
                                    padding: const EdgeInsets.all(AppSpacing.sm),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(6),
                                          margin: const EdgeInsets.only(right: 8),
                                          decoration: BoxDecoration(
                                            color: (conflict ? Colors.orange : Colors.blue).withOpacity(0.18),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            _iconForEvent(e.title),
                                            size: 16,
                                            color: conflict ? Colors.orange : Colors.blue,
                                          ),
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      e.title,
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodyMedium
                                                          ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold),
                                                      maxLines: 1,
                                                      overflow: TextOverflow
                                                          .ellipsis,
                                                    ),
                                                  ),
                                                  if (conflict)
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: Colors.orange
                                                            .withOpacity(0.15),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                      ),
                                                      child: Text(
                                                        bangla
                                                            ? '⚠️ সময় মিলে গেছে'
                                                            : '⚠️ Conflict',
                                                        style: const TextStyle(
                                                          fontSize: 9,
                                                          color: Colors.orange,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${TimeFormat.fromDateTime(e.startTime, bangla: bangla)} - ${TimeFormat.fromDateTime(e.endTime, bangla: bangla)}',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: context
                                                          .colors.onSurfaceMuted,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    )
                : const SizedBox(
                    key: ValueKey('disconnected'),
                    child: SizedBox.shrink(),
                  ),
            ),
          ],
        ),
      );
    }),
    );
  }
}


