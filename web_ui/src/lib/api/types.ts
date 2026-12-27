import type { components } from './types.gen';

type Schemas = components['schemas'];

export type Role = Schemas['Role'];
export type ApiErrorBody = Schemas['Error'];
export type LoginResponse = Schemas['LoginResponse'];
export type Session = Schemas['Session'];
export type Access = Schemas['Access'];
export type Action = Schemas['Action'];
export type ActionRequest = Schemas['ActionRequest'];
export type DispatchResult = Schemas['DispatchResult'];
export type LensAxis = Schemas['LensAxis'];
export type Projector = Schemas['Projector'];
export type Group = Schemas['Group'];
export type Config = Schemas['Config'];
export type Confirmations = Schemas['Confirmations'];
export type ConfirmWhen = Schemas['ConfirmWhen'];
export type ColumnId = Schemas['ColumnId'];
export type TableLayout = Schemas['TableLayout'];
export type Density = Schemas['Density'];
export type SnapshotEvent = Schemas['SnapshotEvent'];
export type ProjectEvent = Schemas['ProjectEvent'];
export type Alignment = Schemas['Alignment'];
export type AlignmentRole = Schemas['AlignmentRole'];
export type AlignmentPresetId = Schemas['AlignmentPresetId'];
export type AlignmentStepOrder = Schemas['AlignmentStepOrder'];
export type PreviewStatus = Schemas['PreviewStatus'];
export type PreviewFrame = Schemas['PreviewFrame'];
export type PreShowRequest = Schemas['PreShowRequest'];
export type Panel = Schemas['Panel'];
export type PanelPage = Schemas['PanelPage'];
export type PanelCard = Schemas['PanelCard'];
export type PanelItem = Schemas['PanelItem'];
export type PanelOption = Schemas['PanelOption'];
export type PanelRange = Schemas['PanelRange'];
export type StreamEvent = Schemas['StreamEvent'];
export type PanelValuesRequest = Schemas['PanelValuesRequest'];
export type PanelValues = Schemas['PanelValues'];
export type PanelSentEvent = Schemas['PanelSentEvent'];
export type PanelValue = Schemas['PanelValue'];
export type Alerts = Schemas['Alerts'];
export type Alert = Schemas['Alert'];
export type AlertRule = Schemas['AlertRule'];
export type AlertSeverity = Schemas['AlertSeverity'];
export type ErrorItem = Schemas['ErrorItem'];
export type AcknowledgeRequest = Schemas['AcknowledgeRequest'];
export type AcknowledgeResult = Schemas['AcknowledgeResult'];
export type RefreshResult = Schemas['RefreshResult'];
export type AlignmentOp =
  | 'enter'
  | 'exit'
  | 'next'
  | 'prev'
  | 'focus'
  | 'neighbours'
  | 'diagonals'
  | 'showAll'
  | 'preset'
  | 'focusedPattern'
  | 'othersPattern'
  | 'stepOrder';
export type MonitoringStatus = Schemas['MonitoringStatus'];
export type Problem = Schemas['Problem'];
export type ProblemLevel = Schemas['ProblemLevel'];
