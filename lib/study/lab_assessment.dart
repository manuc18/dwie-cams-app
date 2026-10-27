import 'study_models.dart';

enum LabAssessmentPhase { preExperiment, postFirstExperiment, postExperiment }

enum LabWorkflowStage {
  locked,
  prePss10,
  firstExperiment,
  postTaskRating,
  preVasF,
  experiment,
  postVasF,
  complete,
}

final class LabAssessmentState {
  const LabAssessmentState({required this.stage, required this.labSessionId});

  factory LabAssessmentState.fromEvents(
    Iterable<StudyEvent> events, {
    required String labSessionId,
    required bool hasFirstExperiment,
  }) {
    final types = events.map((event) => event.type).toSet();
    final stage = types.contains(EventType.labEnded)
        ? LabWorkflowStage.complete
        : types.contains(EventType.labExperimentEnded)
        ? LabWorkflowStage.postVasF
        : types.contains(EventType.labExperimentStarted) ||
              events.any(
                (event) =>
                    event.type == EventType.vasFSubmitted &&
                    event.payload['assessment_phase'] ==
                        LabAssessmentPhase.preExperiment.name,
              )
        ? LabWorkflowStage.experiment
        : hasFirstExperiment &&
              types.contains(EventType.postTaskRatingSubmitted)
        ? LabWorkflowStage.preVasF
        : hasFirstExperiment &&
              types.contains(EventType.labFirstExperimentEnded)
        ? LabWorkflowStage.postTaskRating
        : hasFirstExperiment && types.contains(EventType.pss10Submitted)
        ? LabWorkflowStage.firstExperiment
        : types.contains(EventType.pss10Submitted)
        ? LabWorkflowStage.preVasF
        : types.contains(EventType.labStarted)
        ? LabWorkflowStage.prePss10
        : LabWorkflowStage.locked;
    return LabAssessmentState(stage: stage, labSessionId: labSessionId);
  }

  final LabWorkflowStage stage;
  final String labSessionId;
}
