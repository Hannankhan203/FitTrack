package com.example.fittrack.motivation

import java.util.Locale
import kotlin.random.Random

/**
 * Core habit pillars covered by FitTrack's offline motivational notification catalog.
 */
enum class MotivationalCategory(
    val id: String,
    val label: String,
) {
    CONSISTENCY("consistency", "Consistency"),
    WORKOUTS("workouts", "Workouts"),
    MOVEMENT_AND_STEPS("movement_and_steps", "Movement & Steps"),
    HYDRATION("hydration", "Hydration"),
    NUTRITION("nutrition", "Nutrition"),
    RECOVERY("recovery", "Recovery"),
    HEALTHY_HABITS("healthy_habits", "Healthy Habits");

    companion object {
        fun fromId(raw: String?): MotivationalCategory? {
            val normalized = raw?.trim()?.lowercase(Locale.ROOT) ?: return null
            return entries.firstOrNull { it.id == normalized }
        }
    }
}

/**
 * Immutable motivational message definition for offline notification presentation.
 */
data class MotivationalMessage(
    val id: String,
    val category: MotivationalCategory,
    val title: String,
    val body: String,
    val habitTip: String? = null,
)

/**
 * Input parameters for pure, non-mutating motivational message selection.
 */
data class MotivationalSelectionInput(
    val recentMessageIds: List<String> = emptyList(),
    val lastDeliveredCategory: MotivationalCategory? = null,
    val lastDeliveredDateKey: String? = null,
    val currentDateKey: String? = null,
    val random: Random = Random.Default,
)

/**
 * Selection outcome produced without mutating any persisted delivery history.
 */
data class MotivationalSelectionResult(
    val message: MotivationalMessage,
    val exhaustedRecentHistory: Boolean,
    val avoidedSameDayCategoryRepeat: Boolean,
)

/**
 * Curated offline motivational catalog and deterministic, non-mutating selection
 * engine for FitTrack.
 *
 * Contains 49 original, concise, guilt-free messages balanced evenly across 7
 * sustainable health pillars (7 messages per category).
 */
object MotivationalMessageCatalog {
    const val MAX_RECENT_HISTORY = 20

    val messages: List<MotivationalMessage> = listOf(
        // Consistency (7)
        MotivationalMessage(
            id = "consistency_01",
            category = MotivationalCategory.CONSISTENCY,
            title = "Small sessions still count",
            body = "Showing up for ten minutes today keeps your rhythm alive better than waiting for a free hour.",
            habitTip = "Pick the shortest version of today's routine and start.",
        ),
        MotivationalMessage(
            id = "consistency_02",
            category = MotivationalCategory.CONSISTENCY,
            title = "Build the streak of effort",
            body = "A quieter day is still progress when you keep your routine gentle and steady.",
            habitTip = "Check off one manageable habit before evening.",
        ),
        MotivationalMessage(
            id = "consistency_03",
            category = MotivationalCategory.CONSISTENCY,
            title = "Steady beats all-or-nothing",
            body = "Missing yesterday does not erase what you built—today is simply the next brick.",
            habitTip = "Return to your normal schedule without trying to make up double.",
        ),
        MotivationalMessage(
            id = "consistency_04",
            category = MotivationalCategory.CONSISTENCY,
            title = "Keep the promise light",
            body = "Habits stick when the daily bar feels doable even on your busiest weeknights.",
            habitTip = "Set out what you need for tomorrow's session tonight.",
        ),
        MotivationalMessage(
            id = "consistency_05",
            category = MotivationalCategory.CONSISTENCY,
            title = "Momentum lives in repetition",
            body = "Average days done reliably carry far more weight than occasional bursts.",
            habitTip = "Log what you complete today so you can see the pattern grow.",
        ),
        MotivationalMessage(
            id = "consistency_06",
            category = MotivationalCategory.CONSISTENCY,
            title = "Start where your energy is",
            body = "Adjusting the pace to match today's schedule is how long-term routines survive.",
            habitTip = "Scale the effort down, keep the time block intact.",
        ),
        MotivationalMessage(
            id = "consistency_07",
            category = MotivationalCategory.CONSISTENCY,
            title = "One honest check-in",
            body = "Staying connected with your goals takes clarity, not perfection.",
            habitTip = "Review today's plan and choose your next calm step.",
        ),

        // Workouts (7)
        MotivationalMessage(
            id = "workouts_01",
            category = MotivationalCategory.WORKOUTS,
            title = "Warm-ups earn the session",
            body = "Starting with five easy minutes often turns reluctance into steady workout momentum.",
            habitTip = "Begin with light mobility before deciding how hard to push.",
        ),
        MotivationalMessage(
            id = "workouts_02",
            category = MotivationalCategory.WORKOUTS,
            title = "Train for next month's strength",
            body = "Clean reps and controlled effort today build capacity your future workouts will thank you for.",
            habitTip = "Leave one or two solid reps in reserve on your main sets.",
        ),
        MotivationalMessage(
            id = "workouts_03",
            category = MotivationalCategory.WORKOUTS,
            title = "Cardio at a conversational pace",
            body = "Moderate, sustainable cardio strengthens your endurance without draining the rest of your day.",
            habitTip = "Aim for a pace where you can still speak in short phrases.",
        ),
        MotivationalMessage(
            id = "workouts_04",
            category = MotivationalCategory.WORKOUTS,
            title = "Quality over exhaustion",
            body = "Leaving a workout feeling capable is a sign of smart pacing, not holding back.",
            habitTip = "Focus on steady form through your final set.",
        ),
        MotivationalMessage(
            id = "workouts_05",
            category = MotivationalCategory.WORKOUTS,
            title = "Short workouts move the needle",
            body = "Even two or three focused exercises keep strength adaptations moving forward.",
            habitTip = "Pair a push, a pull, and a leg movement when short on time.",
        ),
        MotivationalMessage(
            id = "workouts_06",
            category = MotivationalCategory.WORKOUTS,
            title = "Respect your training rhythm",
            body = "Progress comes from pairing focused sessions with steady, repeatable weeks.",
            habitTip = "Jot down your weights or duration right after you finish.",
        ),
        MotivationalMessage(
            id = "workouts_07",
            category = MotivationalCategory.WORKOUTS,
            title = "Your pace is valid",
            body = "Competing only with last month's baseline keeps training grounded and enjoyable.",
            habitTip = "Add a single rep or one extra minute when it feels earned.",
        ),

        // Movement and Steps (7)
        MotivationalMessage(
            id = "movement_01",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Break up the afternoon sit",
            body = "A brisk five-minute walk refreshes focus and loosens stiff hips after desk time.",
            habitTip = "Take a short loop outside or down the hall between tasks.",
        ),
        MotivationalMessage(
            id = "movement_02",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Steps accumulate quietly",
            body = "Small walks after meals and errands add up to real cardiovascular support over the week.",
            habitTip = "Add a ten-minute stroll after lunch or dinner today.",
        ),
        MotivationalMessage(
            id = "movement_03",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Let daylight reset your energy",
            body = "Stepping outside for natural light and easy movement lifts afternoon sluggishness.",
            habitTip = "Leave your headphones behind for a calm ten-minute walk.",
        ),
        MotivationalMessage(
            id = "movement_04",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Gentle motion counts",
            body = "Your body benefits from frequent light movement just as much as structured exercise.",
            habitTip = "Stand and stretch your shoulders for sixty seconds right now.",
        ),
        MotivationalMessage(
            id = "movement_05",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Walk at an easy cadence",
            body = "An unhurried walk clears mental clutter while keeping daily activity consistent.",
            habitTip = "Take the stairs for a single floor when you have the energy.",
        ),
        MotivationalMessage(
            id = "movement_06",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Post-meal walk benefits",
            body = "Ten relaxed minutes on your feet after eating supports digestion and steady energy.",
            habitTip = "Pair an evening call or podcast with a slow neighborhood walk.",
        ),
        MotivationalMessage(
            id = "movement_07",
            category = MotivationalCategory.MOVEMENT_AND_STEPS,
            title = "Keep joints happily moving",
            body = "Regular daily steps keep ankles, knees, and back feeling ready for harder training days.",
            habitTip = "Park a bit farther out or hop off one stop early today.",
        ),

        // Hydration (7)
        MotivationalMessage(
            id = "hydration_01",
            category = MotivationalCategory.HYDRATION,
            title = "Steady sips beat catching up",
            body = "Small amounts of water across the day keep hydration effortless and support focus.",
            habitTip = "Keep a glass or bottle within arm's reach where you work.",
        ),
        MotivationalMessage(
            id = "hydration_02",
            category = MotivationalCategory.HYDRATION,
            title = "Afternoon slump check-in",
            body = "Mild dehydration often feels like fatigue—a glass of water can steady your afternoon.",
            habitTip = "Drink a full glass before reaching for another coffee.",
        ),
        MotivationalMessage(
            id = "hydration_03",
            category = MotivationalCategory.HYDRATION,
            title = "Anchor water to daily cues",
            body = "Linking a glass of water to meals or breaks turns hydration into an automatic habit.",
            habitTip = "Take a few sips right after standing up from your desk.",
        ),
        MotivationalMessage(
            id = "hydration_04",
            category = MotivationalCategory.HYDRATION,
            title = "Support recovery from within",
            body = "Good hydration helps muscles recover smoothly and keeps training sessions feeling sharper.",
            habitTip = "Refill your bottle right after your workout finishes.",
        ),
        MotivationalMessage(
            id = "hydration_05",
            category = MotivationalCategory.HYDRATION,
            title = "Start ahead before evening",
            body = "Getting most of your fluids in earlier prevents late-night catching up before sleep.",
            habitTip = "Finish half your daily target by mid-afternoon.",
        ),
        MotivationalMessage(
            id = "hydration_06",
            category = MotivationalCategory.HYDRATION,
            title = "Notice how hydrated feels",
            body = "Even a slight bump in regular water intake can noticeably brighten concentration.",
            habitTip = "Add a slice of citrus or mint if plain water feels dull.",
        ),
        MotivationalMessage(
            id = "hydration_07",
            category = MotivationalCategory.HYDRATION,
            title = "Refresh your water bottle",
            body = "Fresh cold water nearby removes friction so staying hydrated takes zero willpower.",
            habitTip = "Top up your bottle next time you walk past the kitchen.",
        ),

        // Nutrition (7)
        MotivationalMessage(
            id = "nutrition_01",
            category = MotivationalCategory.NUTRITION,
            title = "Fuel for steady energy",
            body = "Balanced meals with protein, fiber, and color keep hunger calm and energy even.",
            habitTip = "Add one fruit or vegetable side to your next meal.",
        ),
        MotivationalMessage(
            id = "nutrition_02",
            category = MotivationalCategory.NUTRITION,
            title = "Nourish without rigid rules",
            body = "One flexible meal fits naturally inside a week of thoughtful, balanced choices.",
            habitTip = "Focus on what you can add to your plate rather than cut out.",
        ),
        MotivationalMessage(
            id = "nutrition_03",
            category = MotivationalCategory.NUTRITION,
            title = "Protein supports daily recovery",
            body = "Including a reliable protein source at meals helps preserve strength and steady fullness.",
            habitTip = "Plan a simple protein option for your next snack or dinner.",
        ),
        MotivationalMessage(
            id = "nutrition_04",
            category = MotivationalCategory.NUTRITION,
            title = "Pause and enjoy your meal",
            body = "Eating a bit more slowly lets your body notice fullness cues naturally.",
            habitTip = "Take two unhurried breaths before your first bite.",
        ),
        MotivationalMessage(
            id = "nutrition_05",
            category = MotivationalCategory.NUTRITION,
            title = "Awareness over perfection",
            body = "Logging meals is a flashlight for learning patterns, never a report card.",
            habitTip = "Record your next meal roughly and move on with your day.",
        ),
        MotivationalMessage(
            id = "nutrition_06",
            category = MotivationalCategory.NUTRITION,
            title = "Prep makes busy days kind",
            body = "Having simple staples washed or cooked removes decision fatigue when dinner runs late.",
            habitTip = "Keep two quick, nourishing meal backups on your grocery list.",
        ),
        MotivationalMessage(
            id = "nutrition_07",
            category = MotivationalCategory.NUTRITION,
            title = "Feed the work you ask for",
            body = "Active bodies run best when you fuel workouts reliably rather than under-eating.",
            habitTip = "Pair carbs and protein within a couple hours of training.",
        ),

        // Recovery (7)
        MotivationalMessage(
            id = "recovery_01",
            category = MotivationalCategory.RECOVERY,
            title = "Rest is part of training",
            body = "Strength and endurance actually adapt while you rest—recovery days earn future gains.",
            habitTip = "Treat today's rest or light stretch as intentional progress.",
        ),
        MotivationalMessage(
            id = "recovery_02",
            category = MotivationalCategory.RECOVERY,
            title = "Protect tonight's wind-down",
            body = "Consistent sleep does more for workout energy and mood than any extra set can.",
            habitTip = "Dim bright screens thirty minutes earlier tonight.",
        ),
        MotivationalMessage(
            id = "recovery_03",
            category = MotivationalCategory.RECOVERY,
            title = "Listen when soreness speaks",
            body = "Swapping a heavy session for mobility or an easy walk keeps you healthy all season.",
            habitTip = "Spend five minutes loosening tight calves, hips, or upper back.",
        ),
        MotivationalMessage(
            id = "recovery_04",
            category = MotivationalCategory.RECOVERY,
            title = "Unclench your shoulders",
            body = "Mental stress draws from the same recovery pool as physical training—give both space.",
            habitTip = "Drop your shoulders, exhale slowly, and relax your jaw.",
        ),
        MotivationalMessage(
            id = "recovery_05",
            category = MotivationalCategory.RECOVERY,
            title = "Ease out of busy days",
            body = "A calm evening transition helps your nervous system settle into deeper, restorative sleep.",
            habitTip = "Set tomorrow's top priority down on paper before bed.",
        ),
        MotivationalMessage(
            id = "recovery_06",
            category = MotivationalCategory.RECOVERY,
            title = "Sustainable pace wins the year",
            body = "Finishing a week with energy left in the tank keeps health habits enjoyable long term.",
            habitTip = "Schedule at least one low-pressure active recovery day.",
        ),
        MotivationalMessage(
            id = "recovery_07",
            category = MotivationalCategory.RECOVERY,
            title = "Breathe between commitments",
            body = "Two quiet minutes between tasks lowers tension before it stacks up by evening.",
            habitTip = "Take five slow nasal breaths before starting your next block.",
        ),

        // Healthy Habits (7)
        MotivationalMessage(
            id = "habits_01",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Design the easy choice",
            body = "Small friction tweaks—like shoes by the door—carry routines on low-motivation days.",
            habitTip = "Make one healthy choice visibly easier in your space today.",
        ),
        MotivationalMessage(
            id = "habits_02",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Zoom out to the month",
            body = "Healthy routines live across weeks and seasons, never inside a single imperfect afternoon.",
            habitTip = "Look at how many small wins you stacked over the past seven days.",
        ),
        MotivationalMessage(
            id = "habits_03",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Stack one habit onto another",
            body = "Attaching a new action to an existing daily anchor helps it stick with minimal effort.",
            habitTip = "Pair stretching or water with your morning coffee or tea.",
        ),
        MotivationalMessage(
            id = "habits_04",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Care beats pressure",
            body = "Treating movement and food as ways to care for yourself lasts longer than strict willpower.",
            habitTip = "Choose one action today simply because you will feel better afterward.",
        ),
        MotivationalMessage(
            id = "habits_05",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Notice non-scale wins",
            body = "Steadier mood, better sleep, and easier stairs are meaningful proof your habits are working.",
            habitTip = "Take note of one energy or strength win from this week.",
        ),
        MotivationalMessage(
            id = "habits_06",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Keep routines realistic",
            body = "A plan built for real life survives travel, deadlines, and unexpected schedule changes.",
            habitTip = "Pick a fallback ten-minute routine for hectic days.",
        ),
        MotivationalMessage(
            id = "habits_07",
            category = MotivationalCategory.HEALTHY_HABITS,
            title = "Celebrate the quiet follow-through",
            body = "Every glass of water, balanced meal, and short walk reinforces the identity you are building.",
            habitTip = "Acknowledge what you have already done well today.",
        ),
    )

    private val messagesById: Map<String, MotivationalMessage> = messages.associateBy { it.id }

    fun byId(id: String?): MotivationalMessage? {
        val trimmed = id?.trim() ?: return null
        return messagesById[trimmed]
    }

    fun byCategory(category: MotivationalCategory): List<MotivationalMessage> =
        messages.filter { it.category == category }

    fun isValidMessageId(id: String?): Boolean = byId(id) != null

    /**
     * Selects a single motivational message deterministically using [input] without
     * mutating [input] or any external state.
     *
     * Rules:
     * 1. Excludes messages in [MotivationalSelectionInput.recentMessageIds] when at least
     *    one non-recent message remains; otherwise falls back cleanly while still avoiding
     *    an immediate back-to-back duplicate of the most recently delivered ID when possible.
     * 2. Avoids repeating [MotivationalSelectionInput.lastDeliveredCategory] on the same
     *    local calendar date (`lastDeliveredDateKey == currentDateKey`) whenever alternative
     *    categories exist inside the eligible pool.
     */
    fun selectMessage(
        input: MotivationalSelectionInput = MotivationalSelectionInput(),
        catalog: List<MotivationalMessage> = messages,
    ): MotivationalSelectionResult {
        require(catalog.isNotEmpty()) { "Motivational message catalog must not be empty." }

        val validRecentOrdered = input.recentMessageIds
            .mapNotNull { raw -> catalog.firstOrNull { it.id == raw.trim() }?.id }
        val recentSet = validRecentOrdered.toSet()

        val freshPool = catalog.filterNot { it.id in recentSet }
        val exhaustedRecent = freshPool.isEmpty()

        val basePool = if (!exhaustedRecent) {
            freshPool
        } else {
            val mostRecentId = validRecentOrdered.lastOrNull()
            val nonImmediate = if (mostRecentId != null) {
                catalog.filterNot { it.id == mostRecentId }
            } else {
                catalog
            }
            nonImmediate.ifEmpty { catalog }
        }

        val normalizedLastDate = MotivationIdentifiers.normalizeIsoDate(input.lastDeliveredDateKey)
        val normalizedCurrentDate = MotivationIdentifiers.normalizeIsoDate(input.currentDateKey)
        val shouldVarySameDayCategory =
            input.lastDeliveredCategory != null &&
                normalizedLastDate != null &&
                normalizedCurrentDate != null &&
                normalizedLastDate == normalizedCurrentDate

        val categoryVariedPool = if (shouldVarySameDayCategory) {
            basePool.filterNot { it.category == input.lastDeliveredCategory }
        } else {
            emptyList()
        }

        val avoidedCategoryRepeat = shouldVarySameDayCategory && categoryVariedPool.isNotEmpty()
        val finalPool = if (avoidedCategoryRepeat) categoryVariedPool else basePool

        val index = if (finalPool.size == 1) 0 else input.random.nextInt(finalPool.size)
        return MotivationalSelectionResult(
            message = finalPool[index],
            exhaustedRecentHistory = exhaustedRecent,
            avoidedSameDayCategoryRepeat = avoidedCategoryRepeat,
        )
    }

    fun encodeRecentHistory(ids: List<String>, maxSize: Int = MAX_RECENT_HISTORY): String {
        val cleaned = sanitizeRecentHistory(ids, maxSize)
        return cleaned.joinToString(",")
    }

    fun decodeRecentHistory(raw: String?, maxSize: Int = MAX_RECENT_HISTORY): List<String> {
        if (raw.isNullOrBlank()) return emptyList()
        val tokens = raw.split(',')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
        return sanitizeRecentHistory(tokens, maxSize)
    }

    fun sanitizeRecentHistory(ids: List<String>, maxSize: Int = MAX_RECENT_HISTORY): List<String> {
        val bound = maxSize.coerceAtLeast(1)
        val deduplicatedLatestOrder = ArrayList<String>()
        for (raw in ids) {
            val trimmed = raw.trim()
            if (!isValidMessageId(trimmed)) continue
            deduplicatedLatestOrder.remove(trimmed)
            deduplicatedLatestOrder.add(trimmed)
        }
        return if (deduplicatedLatestOrder.size > bound) {
            deduplicatedLatestOrder.takeLast(bound)
        } else {
            deduplicatedLatestOrder
        }
    }
}
