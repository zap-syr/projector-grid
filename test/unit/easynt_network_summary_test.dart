import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_network_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_network_summary.dart';

void main() {
  group('UI-R-106 summary wording', () {
    test('no problem: nothing to count', () {
      expect(summarizeProblems(const []), isNull);
      expect(
        summarizeProblems(const [
          FieldProblems('IP address'),
          FieldProblems('Gateway'),
        ]),
        isNull,
      );
    });

    test('one warning names its field and lowers the message', () {
      expect(
        summarizeProblems(const [
          FieldProblems('IP address'),
          FieldProblems('Gateway', warnings: [kEasyntGatewayOutsideWarning]),
        ]),
        const ProblemSummary(
          ProblemSummaryTone.warning,
          '1 warning',
          'Gateway: outside the subnet of the IP address',
        ),
      );
    });

    test('the link-local warning is the owner\'s own text', () {
      expect(
        summarizeProblems(const [
          FieldProblems('IP address', warnings: [kEasyntLinkLocalWarning]),
        ])!.detail,
        'IP address: link-local, other devices may not reach it',
      );
    });

    test('several warnings count messages and name fields in form order', () {
      expect(
        summarizeProblems(const [
          FieldProblems(
            'IP address',
            warnings: ['Also used by PT-FAKE2 (10.0.0.50)', 'Another subnet'],
          ),
          FieldProblems('Gateway', warnings: [kEasyntGatewayOutsideWarning]),
        ]),
        const ProblemSummary(
          ProblemSummaryTone.warning,
          '3 warnings',
          'On IP address (2) and Gateway',
        ),
      );
      expect(
        summarizeProblems(const [
          FieldProblems('IP address', warnings: ['a']),
          FieldProblems('Gateway', warnings: ['b']),
          FieldProblems('DNS 1', warnings: ['c']),
        ])!.detail,
        'On IP address, Gateway and DNS 1',
      );
      expect(
        summarizeProblems(const [
          FieldProblems('IP address', warnings: ['a', 'b']),
        ]),
        const ProblemSummary(
          ProblemSummaryTone.warning,
          '2 warnings',
          'On IP address (2)',
        ),
      );
    });

    test('one error says what blocks Configure', () {
      expect(
        summarizeProblems(const [
          FieldProblems('Subnet mask', error: kEasyntMaskError),
        ]),
        const ProblemSummary(
          ProblemSummaryTone.error,
          '1 error: fix it to configure',
          'Subnet mask: enter a valid subnet mask',
        ),
      );
    });

    test('several errors name only the fields', () {
      expect(
        summarizeProblems(const [
          FieldProblems('IP address', error: kEasyntAddressError),
          FieldProblems('Subnet mask', error: kEasyntMaskError),
        ]),
        const ProblemSummary(
          ProblemSummaryTone.error,
          '2 errors: fix them to configure',
          'In IP address and Subnet mask',
        ),
      );
    });

    test('while an error shows the warnings drop out of the summary', () {
      final summary = summarizeProblems(const [
        FieldProblems('IP address', warnings: ['Another subnet']),
        FieldProblems('DNS 1', error: kEasyntAddressError),
      ])!;
      expect(summary.tone, ProblemSummaryTone.error);
      expect(summary.detail, 'DNS 1: enter a valid IPv4 address');
    });
  });

  group('QA-100 the help text follows the change', () {
    test('DHCP, a moved address, and an address that stays', () {
      expect(
        easyntNetworkHelpText(dhcp: true, ipChanged: true),
        'The address comes from the DHCP server. '
        'Discovery re-checks it by MAC.',
      );
      expect(
        easyntNetworkHelpText(dhcp: false, ipChanged: true),
        'The projector reconnects on the new address. '
        'Discovery re-checks it by MAC.',
      );
      expect(
        easyntNetworkHelpText(dhcp: false, ipChanged: false),
        'Discovery re-checks the settings by MAC.',
      );
    });
  });
}
