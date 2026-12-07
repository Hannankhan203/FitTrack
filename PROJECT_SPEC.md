# FitTrack project specification

## Identity and purpose

FitTrack is a personal fitness, workout, and nutrition tracking application. Its purpose is to provide an extensible place for people to track personal wellness activity as approved features are defined.

## Technology

- Flutter 3.47.6 and Dart 3.13.5
- Material 3
- Flutter SDK packages only in the foundation

## Design direction

Use emerald as the primary brand color, supported by teal and neutral surfaces. The interface should feel polished, calm, readable, and accessible in both light and dark appearances.

## Extensibility

Keep feature code organized by feature and separate presentation, domain, and data responsibilities when those layers are needed. Add no unapproved detailed product behavior. No authentication or backend is established in this foundation.

## Current application shell

The foundation launches into a five-destination shell (Home, Workouts, Nutrition, Progress, and Profile). The four future feature destinations are informational empty states; this navigation scaffold does not provide fitness tracking behavior or store personal data.
