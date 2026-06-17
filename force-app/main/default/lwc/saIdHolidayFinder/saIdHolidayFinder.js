/**
 * saIdHolidayFinder.js
 * ─────────────────────────────────────────────────────────────────
 * LWC controller for the SA ID Holiday Finder component.
 *
 * Responsibilities
 *  • Real-time client-side SA ID validation (format + Luhn)
 *  • Drives UI state: input styling, button enable/disable,
 *    character-progress dots, error messages
 *  • Calls Apex SAIDHolidayController.processIDNumber()
 *  • Transforms the Apex result for the template (formatted dates,
 *    per-holiday day/month fields, computed labels)
 * ─────────────────────────────────────────────────────────────────
 */
import { LightningElement, track } from 'lwc';
import processIDNumber from '@salesforce/apex/SAIDHolidayController.processIDNumber';

// Month abbreviations for the holiday date badge
const MONTHS = ['JAN','FEB','MAR','APR','MAY','JUN',
                 'JUL','AUG','SEP','OCT','NOV','DEC'];

export default class SaIdHolidayFinder extends LightningElement {

    // ─── Reactive state ──────────────────────────────────────────────────────
    @track idNumber       = '';
    @track validationError = null;   // client-side validation message
    @track serverError    = null;    // Apex / callout error
    @track isLoading      = false;
    @track result         = null;    // IDDecodeResult from Apex

    // ─── Input handler ────────────────────────────────────────────────────────
    handleInput(event) {
        // Strip non-numeric characters as the user types
        const raw = event.target.value.replace(/\D/g, '').substring(0, 13);
        this.idNumber = raw;
        event.target.value = raw;   // keep the DOM input in sync

        this.serverError = null;
        this.result      = null;

        if (raw.length === 0) {
            this.validationError = null;
            return;
        }

        if (raw.length < 13) {
            this.validationError = `ID Number must be 13 digits (${raw.length} entered so far).`;
            return;
        }

        // Full 13 digits — run Luhn
        if (!this.luhnCheck(raw)) {
            this.validationError = 'Invalid ID Number — checksum verification failed. Please check the digits.';
            return;
        }

        this.validationError = null;  // all good
    }

    // ─── Luhn checksum (mirrors server-side logic for instant feedback) ───────
    luhnCheck(idNum) {
        let total = 0;
        let alternate = false;
        for (let i = idNum.length - 1; i >= 0; i--) {
            let digit = parseInt(idNum.charAt(i), 10);
            if (alternate) {
                digit *= 2;
                if (digit > 9) digit -= 9;
            }
            total += digit;
            alternate = !alternate;
        }
        return total % 10 === 0;
    }

    // ─── Search handler ───────────────────────────────────────────────────────
    async handleSearch() {
        if (this.isSearchDisabled) return;

        this.isLoading   = true;
        this.serverError = null;
        this.result      = null;

        try {
            const raw = await processIDNumber({ idNumber: this.idNumber });

            if (!raw.isValid) {
                this.serverError = raw.errorMessage || 'The ID Number is invalid.';
                return;
            }

            // Enrich holidays with pre-split day/month for the template
            const enriched = {
                ...raw,
                holidays: (raw.holidays || []).map(h => {
                    const parts = h.holidayDate ? h.holidayDate.split('-') : [];
                    const monthIdx = parts.length === 3 ? parseInt(parts[1], 10) - 1 : 0;
                    return {
                        ...h,
                        day  : parts[2] || '',
                        month: MONTHS[monthIdx] || ''
                    };
                })
            };

            this.result = enriched;

        } catch (err) {
            this.serverError =
                (err && err.body && err.body.message)
                    ? err.body.message
                    : 'An unexpected error occurred. Please try again.';
        } finally {
            this.isLoading = false;
        }
    }

    // ─── Reset handler ────────────────────────────────────────────────────────
    handleReset() {
        this.idNumber       = '';
        this.validationError = null;
        this.serverError    = null;
        this.result         = null;
        this.isLoading      = false;

        // Clear the input DOM element
        const input = this.template.querySelector('input');
        if (input) input.value = '';
    }

    // ─── Computed properties ──────────────────────────────────────────────────

    get charCount() {
        return this.idNumber.length;
    }

    /** 13 dots — each filled/empty based on current input length */
    get charDots() {
        return Array.from({ length: 13 }, (_, i) => ({
            key: i,
            cls: 'dot ' + (i < this.idNumber.length ? 'dot--filled' : 'dot--empty')
        }));
    }

    get inputClass() {
        if (this.idNumber.length === 0)  return 'id-input';
        if (this.validationError)         return 'id-input id-input--invalid';
        return 'id-input id-input--valid';
    }

    get showValidTick() {
        return this.idNumber.length === 13 && !this.validationError;
    }

    get showInvalidCross() {
        return this.idNumber.length > 0 && !!this.validationError;
    }

    /** Search button disabled if: loading, blank, or validation error */
    get isSearchDisabled() {
        return this.isLoading
            || this.idNumber.length !== 13
            || !!this.validationError;
    }

    get showResults() {
        return !!this.result && !this.isLoading;
    }

    // ─── Result display helpers ───────────────────────────────────────────────

    get formattedDOB() {
        if (!this.result || !this.result.dateOfBirth) return '—';
        const [y, m, d] = this.result.dateOfBirth.split('-');
        const monthIdx  = parseInt(m, 10) - 1;
        return `${MONTHS[monthIdx]} ${parseInt(d, 10)}, ${y}`;
    }

    get genderIcon() {
        if (!this.result) return '👤';
        return this.result.gender === 'Male' ? '👨' : '👩';
    }

    get citizenIcon() {
        return this.result && this.result.isSACitizen ? '🏠' : '🌍';
    }

    get citizenLabel() {
        if (!this.result) return '—';
        return this.result.isSACitizen ? 'SA Citizen' : 'Permanent Resident';
    }

    get searchCountSuffix() {
        return this.result && this.result.searchCount === 1 ? '' : 'es';
    }

    get hasHolidays() {
        return this.result && this.result.holidays && this.result.holidays.length > 0;
    }

    get holidayCount() {
        return this.result && this.result.holidays ? this.result.holidays.length : 0;
    }
}
