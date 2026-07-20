% dmd_component.m - 4-mirror DMD array model for the OptiSystem MATLAB Component
%
% HOW THIS WORKS NOW:
%   OptiSystem creates InputPort1 (Optical CW Laser) and InputPort2 (Electrical NRZ Bits).
%   This script reads the bits, flips the mirrors ON or OFF dynamically, 
%   and applies that switching to the continuous optical beam to create OutputPort1.

%% ------------------------ user settings (edit here) ------------------------
CombineMode      = 'combined';      % Must be 'combined' for this dynamic setup
T_ON             = 0.9416;          % COMSOL power transmittance, +12 deg (ON)
T_OFF            = 0.02;            % COMSOL power transmittance, -12 deg (OFF)
fill_factor      = 0.92;            % active mirror area / total array area
mirror_tolerance = [1.00 0.995 1.003 0.998];  % per-mirror fabrication variation
pitch            = 10.8e-6;         % m, mirror center-to-center spacing
theta_incident   = 0;               % rad, incident beam angle vs array normal

c0 = 299792458;                     % speed of light, m/s
N  = 4;                             % 4 mirrors

%% ---------- standalone test mode (running this file directly) ----------
% If run outside of OptiSystem, it will generate a dummy laser and random bits to test
standalone_test = ~exist('InputPort1', 'var');
if standalone_test
    fprintf('dmd_component: no InputPort1 found, generating dummy test signals.\n');
    nSamp = 128;
    
    % Dummy Optical Signal (Continuous Wave)
    InputPort1 = struct();
    InputPort1.TypeSignal = 'Optical';
    InputPort1.Sampled.Signal = ones(1, nSamp);         
    InputPort1.Sampled.Time = (0:nSamp-1) / 6.4e8;      
    InputPort1.Sampled.CentralFrequency = 193.1e12;     
    
    % Dummy Electrical Signal (Random Bits)
    InputPort2 = struct();
    InputPort2.TypeSignal = 'Electrical';
    bits = randi([0, 1], 1, ceil(nSamp/10));
    elec_sig = repelem(bits, 10);
    InputPort2.Sampled.Signal = elec_sig(1:nSamp); 
end

%% ---------------- per-mirror complex reflection factors ----------------
lambda = 1550e-9; % fallback wavelength
if isfield(InputPort1, 'Sampled') && isstruct(InputPort1.Sampled) ...
        && isfield(InputPort1.Sampled, 'CentralFrequency') ...
        && ~isempty(InputPort1.Sampled(1).CentralFrequency) ...
        && InputPort1.Sampled(1).CentralFrequency > 0
    lambda = c0 / InputPort1.Sampled(1).CentralFrequency;
end

mirror_factor_ON = zeros(1, N);
mirror_factor_OFF = zeros(1, N);

% Pre-calculate the exact physics for both the ON and OFF states
for n = 1:N
    phase_n = (2*pi/lambda) * (n-1) * pitch * sin(theta_incident);
    
    T_n_ON = T_ON * fill_factor * mirror_tolerance(n);
    mirror_factor_ON(n) = sqrt(T_n_ON) * exp(1i*phase_n);
    
    T_n_OFF = T_OFF * fill_factor * mirror_tolerance(n);
    mirror_factor_OFF(n) = sqrt(T_n_OFF) * exp(1i*phase_n);
end

% Coherent array response for all 4 mirrors acting together
H_array_ON = sum(mirror_factor_ON) / N;
H_array_OFF = sum(mirror_factor_OFF) / N;

%% ----------------------------- build outputs -----------------------------
switch lower(CombineMode)
    case 'combined'
        OutputPort1 = InputPort1;
        
        % Check if the electrical control signal (NRZ bits) is connected
        if exist('InputPort2', 'var') && isfield(InputPort2, 'Sampled')
            
            % Extract the electrical voltage over time
            elec_signal = InputPort2.Sampled(1).Signal;
            
            % Establish the voltage threshold (above this is a 1, below is a 0)
            threshold = 0.5 * max(elec_signal);
            
            % Build the time-varying DMD response array (Defaults to OFF)
            % Using size(elec_signal) ensures perfect matrix dimension matching
            H_dynamic = H_array_OFF * ones(size(elec_signal)); 
            
            % Flip mirrors to ON exactly where the voltage crosses the threshold
            H_dynamic(elec_signal > threshold) = H_array_ON;        
            
            % Modulate the continuous light with the physical mirror flips
            if isfield(OutputPort1, 'Sampled') && isstruct(OutputPort1.Sampled)
                for k = 1:numel(OutputPort1.Sampled)
                    OutputPort1.Sampled(k).Signal = OutputPort1.Sampled(k).Signal .* H_dynamic;
                end
            end
            
        else
            % Failsafe: If you forget to connect the NRZ generator, default to a static ON state
            if isfield(OutputPort1, 'Sampled') && isstruct(OutputPort1.Sampled)
                for k = 1:numel(OutputPort1.Sampled)
                    OutputPort1.Sampled(k).Signal = OutputPort1.Sampled(k).Signal * H_array_ON;
                end
            end
        end

    case 'independent'
        error('dmd_component: Independent mode requires a different 4-port dynamic routing setup.');

    otherwise
        error('dmd_component: CombineMode must be ''combined''.');
end

%% --------------------------- standalone report ---------------------------
if standalone_test
    fprintf('Ran standalone test with dynamic bits.\n');
    fprintf('Array response |H_ON|: %.4f (Insertion loss: %.2f dB)\n', abs(H_array_ON), -10*log10(abs(H_array_ON)^2));
    fprintf('Array response |H_OFF|: %.4f (Insertion loss: %.2f dB)\n', abs(H_array_OFF), -10*log10(abs(H_array_OFF)^2));
end