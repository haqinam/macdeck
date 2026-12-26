package com.roamresilient.macdeck.deck

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.roamresilient.macdeck.stage.StagePlan

/** The surface below the fold: a glass trackpad, with a keyboard or controls when they're wanted. */
@Composable
fun DeckView(plan: StagePlan, keyboard: StagePlan.Keyboard, legendLight: Float, insets: StagePlan.Insets, modifier: Modifier = Modifier) { TODO() }

/** Controls over a full-screen picture. They shrink to a sliver of glass when left alone. */
@Composable
fun FloatingControls(modifier: Modifier = Modifier) { TODO() }
