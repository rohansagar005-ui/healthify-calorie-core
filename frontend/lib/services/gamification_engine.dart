import 'dart:math' as math;
import '../models/models.dart';

class DailyQuestItem {
  final String title;
  final int xpReward;
  final bool completed;

  const DailyQuestItem({
    required this.title,
    required this.xpReward,
    required this.completed,
  });
}

class WeightProjection {
  final double currentWeightKg;
  final double targetWeightKg;
  final double dailyDeficitKcal;
  final double weeklyChangeKg;
  final double monthlyChangeKg;
  final double projectedWeekWeightKg;
  final double projectedMonthWeightKg;
  final double? weeksToGoal;
  final String paceLabel;

  const WeightProjection({
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.dailyDeficitKcal,
    required this.weeklyChangeKg,
    required this.monthlyChangeKg,
    required this.projectedWeekWeightKg,
    required this.projectedMonthWeightKg,
    required this.weeksToGoal,
    required this.paceLabel,
  });
}

class GamificationSnapshot {
  final int xp;
  final int level;
  final int xpIntoLevel;
  final int xpPerLevel;
  final String rankTitle;
  final int streakDays;
  final bool buddyHappy;
  final String buddyHeadline;
  final String buddyMessage;
  final List<DailyQuestItem> dailyQuests;
  final WeightProjection projection;

  const GamificationSnapshot({
    required this.xp,
    required this.level,
    required this.xpIntoLevel,
    required this.xpPerLevel,
    required this.rankTitle,
    required this.streakDays,
    required this.buddyHappy,
    required this.buddyHeadline,
    required this.buddyMessage,
    required this.dailyQuests,
    required this.projection,
  });

  int get completedQuestsCount => dailyQuests.where((q) => q.completed).length;
}

class GamificationEngine {
  static const int xpPerLevel = 150;
  static const double kcalPerKg = 7700.0;

  static GamificationSnapshot evaluate({
    required UserProfile user,
    required DailySummary? summary,
    required TrackerDailyState? trackers,
    required StreakSummary? streaks,
    required List<HistoryDay> history,
    String? todayIso,
  }) {
    final today = todayIso ?? DateTime.now().toIso8601String().substring(0, 10);
    final currentWeight = trackers?.currentWeightKg ?? user.weightKg;
    final targetWeight = trackers?.targetWeightKg ?? user.targetWeightKg;

    // Gather meaningful past/recent logged days (>= 600 kcal) so partial-day snacks don't skew forecasts.
    final fullDays = history
        .where((h) => h.diaryDate != today && h.calories >= 600)
        .take(7)
        .toList();

    final todayBurnBonus = summary?.totalBurnedCalories ?? 0;
    final double dailyDeficit;
    final String paceLabel;

    if (fullDays.length >= 2) {
      final avgIntake =
          fullDays.fold<double>(0, (s, d) => s + d.calories) / fullDays.length;
      dailyDeficit = (user.tdee + (todayBurnBonus * 0.35)) - avgIntake;
      paceLabel = 'Based on your ${fullDays.length}-day intake pace';
    } else if (summary != null && summary.consumedCalories >= 600) {
      dailyDeficit = user.tdee - summary.netCalories;
      paceLabel = 'Based on today\'s net calorie pace';
    } else {
      dailyDeficit = (user.tdee - user.dailyCalorieBudget) + (todayBurnBonus * 0.5);
      paceLabel = 'Based on your daily calorie plan';
    }

    // Clamp extreme theoretical projections to realistic human bounds (-2.5 to +2.0 kg/week).
    final weeklyChange = (-(dailyDeficit * 7.0) / kcalPerKg).clamp(-2.5, 2.0);
    final monthlyChange = (-(dailyDeficit * 30.0) / kcalPerKg).clamp(-10.0, 8.0);
    final weekWeight = (currentWeight + weeklyChange).clamp(30.0, 300.0);
    final monthWeight = (currentWeight + monthlyChange).clamp(30.0, 300.0);

    double? weeksToGoal;
    final deltaToGoal = targetWeight - currentWeight;
    if (deltaToGoal.abs() >= 0.2 &&
        weeklyChange.abs() >= 0.05 &&
        ((deltaToGoal < 0 && weeklyChange < 0) ||
            (deltaToGoal > 0 && weeklyChange > 0))) {
      weeksToGoal = deltaToGoal.abs() / weeklyChange.abs();
    }

    final projection = WeightProjection(
      currentWeightKg: currentWeight,
      targetWeightKg: targetWeight,
      dailyDeficitKcal: dailyDeficit,
      weeklyChangeKg: weeklyChange,
      monthlyChangeKg: monthlyChange,
      projectedWeekWeightKg: weekWeight,
      projectedMonthWeightKg: monthWeight,
      weeksToGoal: weeksToGoal,
      paceLabel: paceLabel,
    );

    final foodLogged = (summary?.consumedCalories ?? 0) > 0;
    final workoutLogged = (summary?.workoutBurnedCalories ?? 0) > 0;
    final waterGoalMet =
        trackers != null && trackers.waterGoalMl > 0 && trackers.waterMl >= trackers.waterGoalMl;
    final stepsGoalMet =
        trackers != null && trackers.stepsGoal > 0 && trackers.steps >= trackers.stepsGoal;

    final dailyQuests = [
      DailyQuestItem(title: 'Log a meal today', xpReward: 25, completed: foodLogged),
      DailyQuestItem(title: 'Hit daily water goal', xpReward: 20, completed: waterGoalMet),
      DailyQuestItem(title: 'Reach step target', xpReward: 25, completed: stepsGoalMet),
      DailyQuestItem(title: 'Complete a workout', xpReward: 30, completed: workoutLogged),
    ];

    final s = streaks ?? const StreakSummary();
    final questXp = dailyQuests
        .where((q) => q.completed)
        .fold<int>(0, (sum, q) => sum + q.xpReward);
    final totalXp = math.max(
      0,
      s.currentStreakDays * 30 +
          s.totalLoggedDays * 40 +
          s.workoutsCompleted * 35 +
          s.waterGoalDays * 20 +
          s.progressPhotosCount * 35 +
          questXp,
    );

    final level = (totalXp ~/ xpPerLevel) + 1;
    final xpIntoLevel = totalXp % xpPerLevel;
    final rankTitle = switch (level) {
      <= 2 => 'Starter Spark',
      <= 4 => 'Habit Builder',
      <= 7 => 'Macro Tactician',
      <= 11 => 'Vital Challenger',
      _ => 'Arc Legend',
    };

    final hasActiveMomentum =
        s.currentStreakDays > 0 || foodLogged || workoutLogged || (trackers?.steps ?? 0) >= 1000;
    final displayStreak = s.currentStreakDays > 0
        ? s.currentStreakDays
        : ((foodLogged || workoutLogged) ? 1 : 0);

    final String headline;
    final String message;
    if (hasActiveMomentum) {
      headline = displayStreak >= 2
          ? '$displayStreak-Day Streak Active!'
          : 'Streak Spark Lit!';
      if (weeklyChange < -0.05) {
        message =
            'Keep going! At this pace you\'re projected to drop ${weeklyChange.abs().toStringAsFixed(2)} kg in 1 week and ${monthlyChange.abs().toStringAsFixed(1)} kg in 1 month.';
      } else {
        message = 'Great consistency today! Complete your daily quests to earn bonus XP.';
      }
    } else {
      headline = 'Streak Paused';
      message =
          'Your buddy is worried about his tummy! Log a meal, steps, or workout today to restart your streak.';
    }

    return GamificationSnapshot(
      xp: totalXp,
      level: level,
      xpIntoLevel: xpIntoLevel,
      xpPerLevel: xpPerLevel,
      rankTitle: rankTitle,
      streakDays: displayStreak,
      buddyHappy: hasActiveMomentum,
      buddyHeadline: headline,
      buddyMessage: message,
      dailyQuests: dailyQuests,
      projection: projection,
    );
  }
}
