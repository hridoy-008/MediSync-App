import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../../../core/data/local_store.dart';
import '../../../core/design_system/app_theme.dart';
import '../../../core/design_system/tokens.dart';
import '../../../core/localization/locale_controller.dart';
import '../../../core/utils/google_calendar_service.dart';
import '../../../core/utils/motivational_messages.dart';
import '../../../domain/entities/configs.dart';
import '../../../domain/entities/plan.dart';
import '../../../domain/entities/reminder.dart';
import '../../../domain/entities/user_profile.dart';
import '../../../domain/enums.dart';
import '../../../domain/repositories/config_repository.dart';
import '../../../domain/repositories/profile_repository.dart';
import '../../../domain/repositories/reminder_repository.dart';
import '../../bmi_plan/domain/plan_generator.dart';
import '../../reminders/application/reminder_service.dart';
import '../../reminders/domain/timeline_builder.dart';
import '../../reminders/domain/timeline_item.dart';
import '../../reminders/presentation/reminder_settings_controller.dart';
import 'activity_history_controller.dart';

class DashboardController extends GetxController {
  DashboardController({
    required ReminderRepository reminderRepository,
    required ProfileRepository profileRepository,
    required ReminderService reminderService,
    ConfigRepository? configRepository,
    TimelineBuilder builder = const TimelineBuilder(),
  })  : _reminders = reminderRepository,
        _profiles = profileRepository,
        _service = reminderService,
        _config = configRepository ?? Get.find<ConfigRepository>(),
        _builder = builder;

  final ReminderRepository _reminders;
  final ProfileRepository _profiles;
  final ReminderService _service;
  final ConfigRepository _config;
  final TimelineBuilder _builder;

  final navIndex = 0.obs;
  final loading = true.obs;
  final timeline = <TimelineItem>[].obs;
  final profile = const UserProfile(id: 'me').obs;
  final doneCount = 0.obs;
  final totalCount = 0.obs;
  final takenCount = 0.obs;
  final missedCount = 0.obs;
  final snoozedCount = 0.obs;
  final Rxn<TimelineItem> nextUp = Rxn<TimelineItem>();
  final logs = <ReminderLog>[].obs;
  final currentTime = DateTime.now().obs;
  Timer? _ticker;

  // Requirement 17: Selected Date State
  final selectedDate = DateTime.now().obs;

  bool get isTodaySelected {
    final now = DateTime.now();
    final sel = selectedDate.value;
    return sel.year == now.year && sel.month == now.month && sel.day == now.day;
  }

  // Requirement 8 & 17: Water Tracker
  final waterConsumedGlasses = 0.obs;
  final waterTargetGlasses = 10.obs;

  // Exercise Plan state on Dashboard
  final Rxn<ExercisePlan> exercisePlan = Rxn<ExercisePlan>();
  final completedExercises = <String>[].obs;

  // Live Weather State (Open-Meteo API - matches device weather app data)
  final currentTemperature = 29.obs;
  final weatherCondition = 'Sunny & Clear Skies'.obs;
  final weatherHumidity = '65%'.obs;
  final weatherWind = '12 km/h'.obs;
  final weatherLocation = 'Dhaka, Bangladesh'.obs;
  final isWeatherLoading = false.obs;

  Future<void> fetchLiveWeather() async {
    try {
      isWeatherLoading.value = true;
      final response = await http.get(Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=23.8103&longitude=90.4125&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m'));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final current = data['current'];
        if (current != null) {
          currentTemperature.value = (current['temperature_2m'] as num).round();
          final humidityVal = current['relative_humidity_2m'];
          if (humidityVal != null) {
            weatherHumidity.value = '$humidityVal%';
          }
          final windVal = current['wind_speed_10m'];
          if (windVal != null) {
            weatherWind.value = '$windVal km/h';
          }
          final code = current['weather_code'] as int? ?? 0;
          final isBangla = Get.isRegistered<LocaleController>() &&
              Get.find<LocaleController>().isBangla;
          weatherCondition.value = _weatherDescription(code, isBangla);
        }
      }
    } catch (_) {
      // Fallback silently if offline
    } finally {
      isWeatherLoading.value = false;
    }
  }

  String _weatherDescription(int code, bool bangla) {
    return switch (code) {
      0 => bangla ? 'রোদ ও পরিষ্কার আকাশ' : 'Sunny & Clear Skies',
      1 || 2 || 3 => bangla ? 'আংশিক মেঘলা' : 'Partly Cloudy',
      45 || 48 => bangla ? 'কুয়াশাচ্ছন্ন' : 'Foggy',
      51 || 53 || 55 || 61 || 63 || 65 => bangla ? 'বৃষ্টিপাত' : 'Rain Showers',
      _ => bangla ? 'মনোরম আবহাওয়া' : 'Pleasant Weather',
    };
  }

  // Google Calendar Integration
  final googleCalendarEvents = <GoogleCalendarEvent>[].obs;
  final isGoogleCalendarConnected = false.obs;

  Future<void> connectGoogleCalendar() async {
    final success = await GoogleCalendarService.signIn();
    if (success) {
      isGoogleCalendarConnected.value = true;
      final gEvents =
          await GoogleCalendarService.fetchEventsForDay(selectedDate.value);
      googleCalendarEvents.assignAll(gEvents);
      Get.snackbar(
        'Google Calendar',
        'Successfully connected to Google Calendar!',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } else {
      Get.snackbar(
        'Google Calendar',
        'Failed to connect to Google Calendar.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  Future<void> disconnectGoogleCalendar() async {
    await GoogleCalendarService.signOut();
    isGoogleCalendarConnected.value = false;
    googleCalendarEvents.clear();
    Get.snackbar(
      'Google Calendar',
      'Disconnected from Google Calendar.',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  String _waterKeyForDate(DateTime d) {
    final monthStr = d.month.toString().padLeft(2, '0');
    final dayStr = d.day.toString().padLeft(2, '0');
    return 'water_log_${d.year}-$monthStr-$dayStr';
  }

  String _exerciseKeyForDate(DateTime d) {
    final monthStr = d.month.toString().padLeft(2, '0');
    final dayStr = d.day.toString().padLeft(2, '0');
    return 'exercise_completed_${d.year}-$monthStr-$dayStr';
  }

  @override
  void onInit() {
    super.onInit();
    _profiles.watch().listen(profile.call);
    // Rebuild whenever reminders or logs change.
    _reminders.watchAll().listen((_) => loadDate());
    _reminders.watchLogs().listen((_) => loadDate());
    loadDate();
    fetchLiveWeather();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (isTodaySelected) {
        currentTime.value = DateTime.now();
        nextUp.value = _builder.nextUp(timeline, currentTime.value);
      }
    });
  }

  @override
  void onClose() {
    _ticker?.cancel();
    super.onClose();
  }

  void setTab(int i) => navIndex.value = i;

  Future<void> loadToday() => loadDate(DateTime.now());

  Future<void> selectDate(DateTime date) {
    final cleanDate = DateTime(date.year, date.month, date.day);
    final dateStr =
        '${cleanDate.year}-${cleanDate.month.toString().padLeft(2, '0')}-${cleanDate.day.toString().padLeft(2, '0')}';
    debugPrint('[FIXED DATE CLICK] Selected Date: $dateStr');
    debugPrint('[HISTORY] SELECTED DATE: $dateStr');
    return loadDate(cleanDate);
  }

  Future<void> resetToToday() => loadDate(DateTime.now());

  Future<void> loadDate([DateTime? date]) async {
    if (date != null) {
      selectedDate.value = DateTime(date.year, date.month, date.day);
    }
    final targetDay = selectedDate.value;
    final dateStr =
        '${targetDay.year}-${targetDay.month.toString().padLeft(2, '0')}-${targetDay.day.toString().padLeft(2, '0')}';
    debugPrint('[DATE HISTORY] Loading Date: $dateStr');
    debugPrint('[HISTORY] LOADING DATE: $dateStr');

    final startOfSelectedDay =
        DateTime(targetDay.year, targetDay.month, targetDay.day);
    final startOfNextDay = startOfSelectedDay.add(const Duration(days: 1));
    debugPrint('[DATE HISTORY] Start: $startOfSelectedDay');
    debugPrint('[DATE HISTORY] End: $startOfNextDay');
    debugPrint('[HISTORY] QUERY START: $startOfSelectedDay');
    debugPrint('[HISTORY] QUERY END: $startOfNextDay');

    // Purge any legacy unconfirmed auto-missed meal logs from storage BEFORE querying logs
    if (LocalStore.instance.isReady) {
      for (final raw in LocalStore.instance.logs.values.toList()) {
        final map = LocalStore.normalize(raw);
        final remId = (map['reminderId']?.toString() ?? '').toLowerCase();
        final isMeal = remId.startsWith('rem_meal') ||
            remId.startsWith('meal_') ||
            remId.contains('meal') ||
            map['type'] == 'meal';
        final isMissed = map['status'] == 'missed' || map['action'] == 'missed';
        final isUnconfirmed = map['confirmedAt'] == null;
        if (isMeal && isMissed && isUnconfirmed) {
          final id = map['id']?.toString();
          if (id != null) {
            await _reminders.deleteLog(id);
          }
        }
      }
    }

    final reminders = (await _reminders.getAll()).valueOrNull ?? const [];
    final allLogs = (await _reminders.getLogs()).valueOrNull ?? const [];
    final meals = (await _config.getMeals()).valueOrNull ?? const [];

    DietPlan? dietPlan;
    if (LocalStore.instance.isReady) {
      final rawDiet = LocalStore.instance.singletons.get('diet_plan');
      if (rawDiet != null) {
        try {
          dietPlan = DietPlan.fromMap(LocalStore.normalize(rawDiet));
        } catch (_) {}
      }
    }

    logs.assignAll(allLogs);
    debugPrint('[DATE HISTORY] Total Activity Records: ${allLogs.length}');

    final items = _builder.buildForDay(
      reminders: reminders,
      logs: allLogs,
      day: targetDay,
      meals: meals,
      dietPlan: dietPlan,
    );
    timeline.assignAll(items);
    final a = _builder.adherence(items);
    doneCount.value = a.done;
    totalCount.value = a.total;
    takenCount.value = items.where((i) => i.status == ReminderStatus.taken).length;
    missedCount.value = items.where((i) => i.status == ReminderStatus.missed).length;
    snoozedCount.value = items.where((i) => i.status == ReminderStatus.snoozed).length;
    nextUp.value = _builder.nextUp(items, DateTime.now());
    await _loadWaterTracker(targetDay);
    await _loadExercisePlan(targetDay);
    final gEvents = await GoogleCalendarService.fetchEventsForDay(targetDay);
    googleCalendarEvents.assignAll(gEvents);
    isGoogleCalendarConnected.value = GoogleCalendarService.isConnected;

    debugPrint('[DATE HISTORY] Filtered Records: ${items.length}');
    debugPrint('[HISTORY] RECORDS FOUND: ${items.length}');
    debugPrint('[HISTORY] UI UPDATED: $dateStr');
    loading.value = false;
  }

  Future<void> _loadWaterTracker(DateTime targetDay) async {
    final hydration =
        (await _config.getHydration()).valueOrNull ?? const HydrationConfig();
    final targetMl = hydration.dailyTargetMl;
    waterTargetGlasses.value = (targetMl / 250).round().clamp(1, 99);

    if (LocalStore.instance.isReady) {
      final dynamic rawConsumed =
          LocalStore.instance.singletons.get(_waterKeyForDate(targetDay));
      if (rawConsumed is Map) {
        final val = rawConsumed['glasses'] ??
            rawConsumed['count'] ??
            rawConsumed['consumed'];
        if (val is num) {
          waterConsumedGlasses.value = val.toInt();
        } else {
          waterConsumedGlasses.value = 0;
        }
      } else if (rawConsumed is int) {
        waterConsumedGlasses.value = rawConsumed;
      } else if (rawConsumed is double) {
        waterConsumedGlasses.value = rawConsumed.toInt();
      } else {
        waterConsumedGlasses.value = 0;
      }
    }
  }

  Future<void> incrementWater() async {
    waterConsumedGlasses.value++;
    if (LocalStore.instance.isReady) {
      await LocalStore.instance.singletons.put(
          _waterKeyForDate(selectedDate.value),
          {'glasses': waterConsumedGlasses.value});
    }
  }

  Future<void> decrementWater() async {
    if (waterConsumedGlasses.value <= 0) return;
    waterConsumedGlasses.value--;
    if (LocalStore.instance.isReady) {
      await LocalStore.instance.singletons.put(
          _waterKeyForDate(selectedDate.value),
          {'glasses': waterConsumedGlasses.value});
    }
  }

  Future<void> _loadExercisePlan(DateTime targetDay) async {
    if (LocalStore.instance.isReady) {
      final rawExercise = LocalStore.instance.singletons.get('exercise_plan');
      if (rawExercise != null) {
        try {
          exercisePlan.value =
              ExercisePlan.fromMap(LocalStore.normalize(rawExercise));
        } catch (_) {
          _loadDefaultExercisePlan();
        }
      } else {
        _loadDefaultExercisePlan();
      }
    } else {
      _loadDefaultExercisePlan();
    }

    if (LocalStore.instance.isReady) {
      final dynamic raw =
          LocalStore.instance.singletons.get(_exerciseKeyForDate(targetDay));
      if (raw is List) {
        completedExercises.assignAll(raw.map((e) => e.toString()).toList());
      } else if (raw is Map && raw['completed'] is List) {
        completedExercises.assignAll(
            (raw['completed'] as List).map((e) => e.toString()).toList());
      } else {
        completedExercises.clear();
      }
    } else {
      completedExercises.clear();
    }
  }

  void _loadDefaultExercisePlan() {
    final locale = Get.isRegistered<LocaleController>() &&
            Get.find<LocaleController>().isBangla
        ? 'bn'
        : 'en';
    final category = profile.value.bmiCategory ?? BmiCategory.normal;
    const planner = PlanGenerator();
    exercisePlan.value = planner.exercise(category: category, localeCode: locale);
  }

  Future<void> toggleExerciseCompleted(String exerciseName) async {
    if (completedExercises.contains(exerciseName)) {
      completedExercises.remove(exerciseName);
    } else {
      completedExercises.add(exerciseName);
    }
    if (LocalStore.instance.isReady) {
      await LocalStore.instance.singletons.put(
        _exerciseKeyForDate(selectedDate.value),
        {'completed': completedExercises.toList()},
      );
    }
    if (Get.isRegistered<ActivityHistoryController>()) {
      Get.find<ActivityHistoryController>().loadLogs();
    }
  }

  Future<void> act(TimelineItem item, ReminderAction action) async {
    final status = switch (action) {
      ReminderAction.taken => ReminderStatus.taken,
      ReminderAction.snoozed => ReminderStatus.snoozed,
      ReminderAction.skipped => ReminderStatus.skipped,
      ReminderAction.missed => ReminderStatus.missed,
    };

    // Optimistic instant UI update
    final newLog = ReminderLog(
      id: 'log_${item.reminder.id}_${item.scheduledTime.millisecondsSinceEpoch}',
      reminderId: item.reminder.id,
      type: item.reminder.type,
      scheduledTime: item.scheduledTime,
      firedAt: item.scheduledTime,
      confirmedAt: DateTime.now(),
      action: action,
      status: status,
    );

    logs.removeWhere((l) =>
        l.reminderId == item.reminder.id &&
        l.scheduledTime.toLocal().year == item.scheduledTime.toLocal().year &&
        l.scheduledTime.toLocal().month == item.scheduledTime.toLocal().month &&
        l.scheduledTime.toLocal().day == item.scheduledTime.toLocal().day &&
        l.scheduledTime.toLocal().hour == item.scheduledTime.toLocal().hour &&
        l.scheduledTime.toLocal().minute == item.scheduledTime.toLocal().minute);
    logs.add(newLog);

    final reminders = (await _reminders.getAll()).valueOrNull ?? const [];
    final meals = (await _config.getMeals()).valueOrNull ?? const [];
    DietPlan? dietPlan;
    if (LocalStore.instance.isReady) {
      final rawDiet = LocalStore.instance.singletons.get('diet_plan');
      if (rawDiet != null) {
        try {
          dietPlan = DietPlan.fromMap(LocalStore.normalize(rawDiet));
        } catch (_) {}
      }
    }

    final items = _builder.buildForDay(
      reminders: reminders,
      logs: logs,
      day: selectedDate.value,
      meals: meals,
      dietPlan: dietPlan,
    );
    timeline.assignAll(items);
    final a = _builder.adherence(items);
    doneCount.value = a.done;
    totalCount.value = a.total;
    takenCount.value =
        items.where((i) => i.status == ReminderStatus.taken).length;
    missedCount.value =
        items.where((i) => i.status == ReminderStatus.missed).length;
    snoozedCount.value =
        items.where((i) => i.status == ReminderStatus.snoozed).length;

    if (Get.isRegistered<ActivityHistoryController>()) {
      Get.find<ActivityHistoryController>().loadLogs();
    }

    await _service.logAction(
      reminder: item.reminder,
      scheduledTime: item.scheduledTime,
      action: action,
    );
    await loadDate();

    final isBangla = Get.isRegistered<LocaleController>() &&
        Get.find<LocaleController>().isBangla;
    final msg = getMotivationalMessage(
      activityTitle: item.reminder.title,
      status: status,
      isBangla: isBangla,
    );
    if (msg.isNotEmpty) {
      final successColor = switch (action) {
        ReminderAction.taken => Get.theme.extension<AppColors>()?.success ?? const Color(0xFF2E9E5B),
        ReminderAction.snoozed => Get.theme.extension<AppColors>()?.warning ?? const Color(0xFFE2A13B),
        ReminderAction.skipped => Get.theme.extension<AppColors>()?.onSurfaceMuted ?? const Color(0xFF707070),
        ReminderAction.missed => Get.theme.extension<AppColors>()?.danger ?? const Color(0xFFD32F2F),
      };
      final actionTitle = switch (action) {
        ReminderAction.taken => isBangla ? 'গৃহীত' : 'Taken',
        ReminderAction.snoozed => isBangla ? 'স্নুজ' : 'Snoozed',
        ReminderAction.skipped => isBangla ? 'বাদ' : 'Skipped',
        ReminderAction.missed => isBangla ? 'মিসড' : 'Missed',
      };
      Get.snackbar(
        actionTitle,
        msg,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: successColor,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
        margin: const EdgeInsets.all(AppSpacing.md),
      );
    }
  }

  Future<void> updateMeal(MealConfig updatedMeal) async {
    final currentMeals = (await _config.getMeals()).valueOrNull ?? const [];
    final updated = currentMeals
        .map((m) => m.id == updatedMeal.id ? updatedMeal : m)
        .toList()
      ..sort((a, b) => a.minutesFromMidnight.compareTo(b.minutesFromMidnight));
    await _config.saveMeals(updated);
    await _service.applyHabitReminders();
    if (Get.isRegistered<ReminderSettingsController>()) {
      Get.find<ReminderSettingsController>().meals.assignAll(updated);
    }
    await loadDate();
  }

  // Requirement 11: Medicine Dose Counter (+ / -)
  int getMedicineTargetCount(String reminderId) {
    final medicineItems =
        timeline.where((i) => i.reminder.id == reminderId).toList();
    if (medicineItems.isNotEmpty) return medicineItems.length;
    final item = timeline.firstWhereOrNull((i) => i.reminder.id == reminderId);
    return item?.reminder.recurrence.timesOfDay.length ?? 1;
  }

  int getMedicineCompletedCount(String reminderId) {
    return timeline
        .where((i) =>
            i.reminder.id == reminderId && i.status == ReminderStatus.taken)
        .length;
  }

  Future<void> incrementMedicineDose(String reminderId) async {
    final pendingItem = timeline.firstWhereOrNull(
      (i) =>
          i.reminder.id == reminderId &&
          i.status == ReminderStatus.pending,
    );
    if (pendingItem != null) {
      await act(pendingItem, ReminderAction.taken);
    } else {
      final nonTakenItem = timeline.firstWhereOrNull(
        (i) =>
            i.reminder.id == reminderId &&
            i.status != ReminderStatus.taken,
      );
      if (nonTakenItem != null) {
        await act(nonTakenItem, ReminderAction.taken);
      }
    }
  }

  Future<void> decrementMedicineDose(String reminderId) async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = todayStart.add(const Duration(days: 1));

    final todayLogs = logs
        .where((l) =>
            l.reminderId == reminderId &&
            l.action == ReminderAction.taken &&
            !l.scheduledTime.isBefore(todayStart) &&
            l.scheduledTime.isBefore(todayEnd))
        .toList()
      ..sort((a, b) {
        final timeA = a.confirmedAt ?? a.scheduledTime;
        final timeB = b.confirmedAt ?? b.scheduledTime;
        return timeB.compareTo(timeA);
      });

    if (todayLogs.isNotEmpty) {
      await _reminders.deleteLog(todayLogs.first.id);
      await loadDate();
    }
  }

  Future<void> resetAction(TimelineItem item) async {
    final targetLog = logs.firstWhereOrNull((l) {
      final lt = (l.confirmedAt ?? l.scheduledTime).toLocal();
      final st = item.scheduledTime.toLocal();
      return l.reminderId == item.reminder.id &&
          lt.year == st.year &&
          lt.month == st.month &&
          lt.day == st.day &&
          lt.hour == st.hour &&
          lt.minute == st.minute;
    });
    if (targetLog != null) {
      await _reminders.deleteLog(targetLog.id);
      await loadDate();
    }
  }

  /// Called on app open (and from the foreground notification callback).
  Future<void> onResume() async {
    await _service.refreshSchedule();
    await loadDate();
  }
}
