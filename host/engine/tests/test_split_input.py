import unittest

from delivery_model import Frame, Path
from split_input import Arm, Cost, DIRECT, Unit, compare, serviced, simulate, transport
from split_sweep import resources, source


class SplitTest(unittest.TestCase):
    def setUp(self):
        self.units=[Unit(0,(1,1),1) for _ in range(5)]
        self.costs=[Cost(1,2,10,5,2)]*5

    def test_serial_vs_split(self):
        base=simulate(self.units,self.costs,DIRECT)
        trial=simulate(self.units,self.costs,Arm("worker",15))
        self.assertEqual(base.complete,[2,16,30,44,58])
        self.assertEqual(base.output,[19,33,47,61,75])
        self.assertEqual(trial.complete,[2,6,10,14,18])
        self.assertEqual(trial.output,[19,29,39,49,59])
        row=compare(self.units,base,trial,10,5,0,1)
        self.assertAlmostEqual(row["output_gain"],.6)
        self.assertEqual(row["first_cost"],0)
        self.assertEqual(row["first_slots"],0)

    def test_idle_wake_paid_once(self):
        trial=simulate(self.units,self.costs,Arm("worker",15,1,6))
        self.assertEqual(trial.admission,[21,31,41,51,61])
        self.assertEqual(trial.output[-1],66)

    def test_credit(self):
        trial=simulate(self.units,[Cost(0,0,2,5,1)]*5,Arm("worker",15))
        self.assertEqual(trial.output,[8,15,22,29,36])
        self.assertEqual(serviced(4,4,(5,15)),18)
        self.assertEqual(serviced(9,4,(5,15)),19)
        self.assertEqual(serviced(1,4,(5,15)),5)

    def test_overflow(self):
        base=simulate(self.units,self.costs,DIRECT)
        trial=simulate(self.units,self.costs,Arm("small",1))
        self.assertEqual(trial.unserved,3)
        row=compare(self.units,base,trial,10,5,0,1)
        self.assertEqual(row["status"],"overflow")
        self.assertNotIn("output_gain",row)

    def test_parity_and_loss(self):
        frames=[Frame(0,((1,1),(2,1)))]
        unit,=transport(frames,1000,Path("clear",((0,100),)))
        self.assertEqual(unit.required,4)
        self.assertEqual(unit.arrivals[-1],400000)
        with self.assertRaises(ValueError):
            transport(frames,1000,Path("drop",((0,100),),1))

    def test_unobservable(self):
        base=simulate(self.units,self.costs,DIRECT)
        with self.assertRaises(ValueError):
            compare(self.units,base,base,10,5,0,2)
        with self.assertRaises(ValueError):
            simulate([Unit(0,(1,3),1),Unit(0,(2,),1)],self.costs[:2],DIRECT)

    def test_repeatable(self):
        self.assertEqual(source(10,120,50,1400,True),source(10,120,50,1400,True))
        self.assertEqual(resources(10,10,"cpu",1),resources(10,10,"cpu",1))
